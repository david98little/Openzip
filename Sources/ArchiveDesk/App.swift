import AppKit
import ArchiveCore
import SwiftUI

@main
struct ArchiveDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ArchiveStore.shared
    @StateObject private var settings = AppSettings.shared

    var body: some Scene {
        Window("Openzip", id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(settings)
                .background(OpenWindowBridge().frame(width: 0, height: 0))
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1280, height: 820)
        .commands {
            ArchiveCommands(store: store)
        }

        Settings {
            SettingsView()
                .environmentObject(store)
                .environmentObject(settings)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let forced = ProcessInfo.processInfo.environment["OPENZIP_APPEARANCE"],
           let appearance = AppAppearance(rawValue: forced) {
            appearance.apply()
        } else {
            AppSettings.shared.appearance.apply()
        }
        NSApp.applicationIconImage = BrandAssets.icon
        NSApp.dockTile.display()
        ArchiveService.cleanTransientFilesAtLaunch()
        AppCoordinator.shared.installStatusItem()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(archiveWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        ArchiveStore.shared.prepareForTermination()
    }

    @objc private func archiveWindowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow,
              closing.styleMask.contains(.titled) else { return }
        DispatchQueue.main.async { [weak self, weak closing] in
            self?.terminateIfLastWindowClosed(ignoring: closing)
        }
    }

    private func terminateIfLastWindowClosed(ignoring closing: NSWindow?) {
        guard AppSettings.shared.quitOnLastWindowClose,
              !FloatingToolsController.shared.hasVisibleToolWindow else { return }
        let remaining = NSApp.windows.filter { candidate in
            candidate !== closing && candidate.isVisible && candidate.styleMask.contains(.titled)
        }
        if remaining.isEmpty {
            NSApp.terminate(nil)
        }
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        deliver(filenames.map { URL(fileURLWithPath: $0) })
        sender.reply(toOpenOrPrint: .success)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        deliver(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppSettings.shared.quitOnLastWindowClose && !FloatingToolsController.shared.hasVisibleToolWindow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }

    private func deliver(_ urls: [URL]) {
        guard let first = urls.first else { return }
        Task { @MainActor in
            if first.isFileURL {
                if ArchiveStore.shared.operation == nil {
                    ArchiveStore.shared.open(first)
                }
            } else {
                ExtensionActionRouter.handle(first, store: ArchiveStore.shared)
            }
        }
    }
}

struct ArchiveCommands: Commands {
    @ObservedObject var store: ArchiveStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建压缩包…") { store.showCreateSheet = true }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(store.isBusy)
            Button("打开压缩包…") { store.chooseArchive() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(store.isBusy)
        }

        CommandMenu("压缩包") {
            Button("搜索压缩包") {
                NotificationCenter.default.post(name: .focusArchiveSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(store.listing == nil)

            Divider()

            Button("全部解压…") { store.extractAll() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(store.listing == nil || store.isBusy)
            Button("解压所选项目…") { store.extractSelected() }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(store.selection.isEmpty || store.isBusy)

            Divider()

            Button("添加到压缩包…") { store.addFilesToArchive() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(!store.canEditCurrentArchive || store.isBusy)
            Button("移除所选项目…") { store.requestRemoveSelected() }
                .disabled(store.selection.isEmpty || !store.canEditCurrentArchive || store.isBusy)
            Button("关闭压缩包") { store.closeArchive() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(store.listing == nil || store.isBusy)
        }

        CommandMenu("显示") {
            Button("列表") { store.viewMode = .list }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(store.listing == nil)
            Button("图标") { store.viewMode = .icons }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(store.listing == nil)
            Button("分栏") { store.viewMode = .columns }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(store.listing == nil)
            Divider()
            Button(store.inspectorVisible ? "隐藏检查器" : "显示检查器") {
                store.inspectorVisible.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(store.listing == nil)
            Button("快速预览") { store.toggleQuickPreview() }
                .keyboardShortcut("y", modifiers: [.command, .option])
                .disabled(store.selection.count != 1)
        }

        CommandMenu("工具") {
            Button("Mini 轻量窗口") { FloatingToolsController.shared.toggleMini() }
                .keyboardShortcut("m", modifiers: [.command, .option])
            Button("文件盒") { FloatingToolsController.shared.toggleFileBox() }
                .keyboardShortcut("b", modifiers: [.command, .option])
        }
    }
}

