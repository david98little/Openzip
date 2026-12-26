import AppKit
import ArchiveCore
import SwiftUI

@MainActor
final class AppCoordinator: NSObject {
    static let shared = AppCoordinator()

    weak var mainWindow: NSWindow?
    var openMainWindowAction: (() -> Void)?
    private var statusItem: NSStatusItem?
    private var statusDropView: MenuBarDropView?
    private var activationGuardTarget: NSRunningApplication?
    private var activationGuardResetTask: Task<Void, Never>?
    private let idleStatusTooltip = "Openzip · 点击打开菜单；拖入压缩包用 Mini 打开，拖入文件或文件夹放入文件盒"

    private override init() {
        super.init()
    }

    func registerMainWindow(_ window: NSWindow) {
        mainWindow = window
    }

    func installStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: 38)
        if let button = item.button {
            button.image = BrandAssets.menuBarIcon
            button.imagePosition = .imageOnly
            button.toolTip = idleStatusTooltip
            button.setAccessibilityLabel("Openzip 菜单")

            let dropView = MenuBarDropView(frame: button.bounds)
            dropView.translatesAutoresizingMaskIntoConstraints = false
            dropView.onRouteChange = { [weak self] route in self?.statusDropPreviewChanged(route) }
            dropView.onRouteEnd = { [weak self] in self?.statusDropPreviewEnded() }
            dropView.onDrop = { [weak self] route in self?.statusDropCompleted(route) }
            button.addSubview(dropView)
            NSLayoutConstraint.activate([
                dropView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                dropView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                dropView.topAnchor.constraint(equalTo: button.topAnchor),
                dropView.bottomAnchor.constraint(equalTo: button.bottomAnchor)
            ])
            statusDropView = dropView
        }
        let menu = NSMenu(title: "Openzip")
        menu.addItem(menuItem("打开 Openzip", action: #selector(openMain)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Mini 轻量窗口", action: #selector(toggleMini)))
        menu.addItem(menuItem("文件盒", action: #selector(toggleFileBox)))
        menu.addItem(.separator())
        menu.addItem(menuItem("打开压缩包…", action: #selector(chooseArchive)))
        menu.addItem(menuItem("新建压缩包…", action: #selector(newArchive)))
        menu.addItem(.separator())
        menu.addItem(menuItem("退出 Openzip", action: #selector(quit), key: "q"))
        item.menu = menu
        statusItem = item
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive(_:)),
            name: NSApplication.didBecomeActiveNotification,
            object: NSApp
        )
    }

    /// AppKit activates the owner of a status item when a Finder drag hovers
    /// over it, which would otherwise raise the main window with the mini card.
    /// Remember who was active before that happens so activation can be handed
    /// straight back until the user explicitly opens Openzip again.
    private func armActivationGuard() {
        activationGuardResetTask?.cancel()
        activationGuardResetTask = nil
        guard activationGuardTarget == nil else { return }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let frontmost = NSWorkspace.shared.frontmostApplication, frontmost.processIdentifier != ownPID {
            activationGuardTarget = frontmost
        }
    }

    private func releaseActivationGuard(after delay: Double = 1.0) {
        activationGuardResetTask?.cancel()
        activationGuardResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.activationGuardTarget = nil
            self?.activationGuardResetTask = nil
        }
    }

    func allowExplicitActivation() {
        activationGuardResetTask?.cancel()
        activationGuardResetTask = nil
        activationGuardTarget = nil
    }

    @objc private func appDidBecomeActive(_ notification: Notification) {
        guard let target = activationGuardTarget, !target.isTerminated else { return }
        NSApp.yieldActivation(to: target)
        target.activate(options: [])
    }

    private func statusDropPreviewChanged(_ route: MenuBarDropRoute) {
        armActivationGuard()
        guard let button = statusItem?.button else { return }
        button.image = BrandAssets.menuBarDropIcon
        let message: String
        switch route {
        case .openArchive(let url, let kind):
            message = "松手用 Mini 打开 \(kind.title) · \(url.lastPathComponent)"
        case .fileBox(let urls):
            message = urls.count == 1
                ? "松手把“\(urls[0].lastPathComponent)”放入文件盒"
                : "松手把 \(urls.count) 个项目放入文件盒"
        }
        button.toolTip = message
        button.setAccessibilityLabel(message)
        FloatingToolsController.shared.previewMenuBarDrop(route)
    }

    private func statusDropPreviewEnded() {
        resetStatusDropAppearance()
        FloatingToolsController.shared.cancelMenuBarDropPreview()
        releaseActivationGuard()
    }

    private func statusDropCompleted(_ route: MenuBarDropRoute) {
        resetStatusDropAppearance()
        FloatingToolsController.shared.performMenuBarDrop(route)
        releaseActivationGuard()
    }

    private func resetStatusDropAppearance() {
        guard let button = statusItem?.button else { return }
        button.image = BrandAssets.menuBarIcon
        button.toolTip = idleStatusTooltip
        button.setAccessibilityLabel("Openzip 菜单")
    }

    private func menuItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    func showMainWindow() {
        allowExplicitActivation()
        NSApp.activate(ignoringOtherApps: true)
        if let mainWindow, mainWindow.isVisible || mainWindow.isMiniaturized {
            if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
            mainWindow.makeKeyAndOrderFront(nil)
        } else if let openMainWindowAction {
            openMainWindowAction()
        } else if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func openMain() {
        showMainWindow()
    }

    @objc private func toggleMini() {
        FloatingToolsController.shared.toggleMini()
    }

    @objc private func toggleFileBox() {
        FloatingToolsController.shared.toggleFileBox()
    }

    @objc private func chooseArchive() {
        showMainWindow()
        DispatchQueue.main.async {
            ArchiveStore.shared.chooseArchive()
        }
    }

    @objc private func newArchive() {
        showMainWindow()
        DispatchQueue.main.async {
            let store = ArchiveStore.shared
            guard !store.isBusy else {
                store.alert = AppAlert(title: "先完成当前任务", message: "压缩包仍在读取或当前操作尚未结束，完成后再新建压缩包。")
                return
            }
            store.showCreateSheet = true
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

struct OpenWindowBridge: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                AppCoordinator.shared.openMainWindowAction = {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
    }
}

final class OpenzipFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingToolsController: ObservableObject {
    static let shared = FloatingToolsController()

    @Published var miniPinned = true {
        didSet { if let miniPanel { applyLevel(miniPanel, pinned: miniPinned) } }
    }
    @Published var boxPinned = true {
        didSet { if let boxPanel { applyLevel(boxPanel, pinned: boxPinned) } }
    }
    /// Route previewed while Finder items hover over the menu bar icon.
    @Published private(set) var menuBarDropPreview: MenuBarDropRoute?

    private var miniPanel: OpenzipFloatingPanel?
    private var boxPanel: OpenzipFloatingPanel?
    private var autoShownMiniForDropPreview = false
    private var autoShownFileBoxForDropPreview = false

    var hasVisibleToolWindow: Bool {
        (miniPanel?.isVisible ?? false) || (boxPanel?.isVisible ?? false)
    }

    private init() {}

    // MARK: - Finder drags over the menu bar icon

    /// Pops the matching mini surface while a drag hovers the status icon,
    /// without activating Openzip or interrupting Finder's drag session.
    func previewMenuBarDrop(_ route: MenuBarDropRoute) {
        guard menuBarDropPreview != route else { return }
        dismissAutoShownPreviewPanels()
        menuBarDropPreview = route
        switch route {
        case .openArchive:
            guard miniPanel?.isVisible != true else { return }
            let panel = miniPanel ?? makeMiniPanel()
            miniPanel = panel
            positionNearPointer(panel, size: panel.frame.size, verticalOffset: -12)
            applyLevel(panel, pinned: miniPinned)
            panel.orderFrontRegardless()
            autoShownMiniForDropPreview = true
        case .fileBox:
            guard boxPanel?.isVisible != true else { return }
            let panel = boxPanel ?? makeFileBoxPanel()
            boxPanel = panel
            positionNearPointer(panel, size: panel.frame.size, verticalOffset: -18)
            applyLevel(panel, pinned: boxPinned)
            panel.orderFrontRegardless()
            autoShownFileBoxForDropPreview = true
        }
    }

    func cancelMenuBarDropPreview() {
        menuBarDropPreview = nil
        dismissAutoShownPreviewPanels()
    }

    /// Commits the drop: archives land in Mini ready to browse and extract,
    /// folders and ordinary files go onto the file box shelf. A drop stays
    /// non-activating so an existing main window never comes forward with it.
    func performMenuBarDrop(_ route: MenuBarDropRoute) {
        menuBarDropPreview = nil
        autoShownMiniForDropPreview = false
        autoShownFileBoxForDropPreview = false
        switch route {
        case .openArchive(let url, _):
            showMini(activating: false)
            ArchiveStore.shared.open(url)
        case .fileBox(let urls):
            showFileBox(activating: false)
            FileBoxStore.shared.add(urls)
        }
    }

    private func dismissAutoShownPreviewPanels() {
        if autoShownMiniForDropPreview {
            autoShownMiniForDropPreview = false
            hideMini()
        }
        if autoShownFileBoxForDropPreview {
            autoShownFileBoxForDropPreview = false
            hideFileBox()
        }
    }

    func toggleMini() {
        if let panel = miniPanel, panel.isVisible {
            panel.orderOut(nil)
        } else {
            showMini()
        }
    }

    func showMini(activating: Bool = true) {
        let panel = miniPanel ?? makeMiniPanel()
        miniPanel = panel
        positionNearPointer(panel, size: panel.frame.size, verticalOffset: -12)
        applyLevel(panel, pinned: miniPinned)
        if activating {
            AppCoordinator.shared.allowExplicitActivation()
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func hideMini() {
        miniPanel?.orderOut(nil)
    }

    func toggleFileBox() {
        if let panel = boxPanel, panel.isVisible {
            panel.orderOut(nil)
        } else {
            showFileBox()
        }
    }

    func showFileBox(activating: Bool = true) {
        let panel = boxPanel ?? makeFileBoxPanel()
        boxPanel = panel
        positionNearPointer(panel, size: panel.frame.size, verticalOffset: -18)
        applyLevel(panel, pinned: boxPinned)
        if activating {
            AppCoordinator.shared.allowExplicitActivation()
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func hideFileBox() {
        boxPanel?.orderOut(nil)
    }

    private func makePanel(size: NSSize) -> OpenzipFloatingPanel {
        let panel = OpenzipFloatingPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.level = .floating
        return panel
    }

    private func makeMiniPanel() -> OpenzipFloatingPanel {
        let size = NSSize(width: 388, height: 580)
        let panel = makePanel(size: size)
        let root = MiniArchiveView(tools: self)
            .environmentObject(ArchiveStore.shared)
            .environmentObject(AppSettings.shared)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting
        return panel
    }

    private func makeFileBoxPanel() -> OpenzipFloatingPanel {
        let size = NSSize(width: 412, height: 492)
        let panel = makePanel(size: size)
        let root = FileBoxView(tools: self, box: FileBoxStore.shared)
            .environmentObject(ArchiveStore.shared)
            .environmentObject(AppSettings.shared)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting
        return panel
    }

    private func applyLevel(_ panel: NSPanel, pinned: Bool) {
        panel.level = pinned ? .floating : .normal
        panel.collectionBehavior = pinned ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.managed]
    }

    private func positionNearPointer(_ panel: NSPanel, size: NSSize, verticalOffset: CGFloat) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let visible = screen.visibleFrame
        let gap: CGFloat = 16
        var x = mouse.x + gap
        if x + size.width > visible.maxX - 12 {
            x = mouse.x - size.width - gap
        }
        x = min(max(x, visible.minX + 12), visible.maxX - size.width - 12)
        var top = mouse.y + verticalOffset
        if top - size.height < visible.minY + 12 {
            top = mouse.y + abs(verticalOffset) + size.height + 8
        }
        top = min(top, visible.maxY - 8)
        var y = top - size.height
        y = min(max(y, visible.minY + 12), visible.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
