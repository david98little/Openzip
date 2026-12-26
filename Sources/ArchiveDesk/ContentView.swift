import AppKit
import ArchiveCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var store: ArchiveStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var dropTargeted = false

    var body: some View {
        ZStack {
            AppBackground()
            Group {
                if let listing = store.listing {
                    ArchiveWorkspaceView(listing: listing)
                } else {
                    WelcomeView()
                        .padding(.top, InterfaceMetrics.topBarHeight)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 0) {
                OpenzipTopBar(store: store)
                Spacer(minLength: 0)
            }

            LoadingArchiveOverlay()
            OperationBanner()

            NoticeToast()
                .frame(maxWidth: .infinity)
                .padding(.top, InterfaceMetrics.topBarHeight + 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            HoverPreviewPresenter(
                state: store.isQuickPreviewPresented || dropTargeted ? nil : store.hoverPreview
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            if store.isQuickPreviewPresented {
                QuickPreviewOverlay()
                    .transition(.opacity)
            }

            if dropTargeted {
                DropOverlay(text: dropText, symbol: dropSymbol)
                    .zIndex(30)
            }

            KeyEventMonitor()
                .frame(width: 0, height: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The native unified titlebar is 52 pt tall; 668 pt of content yields a 720 pt minimum window.
        .frame(minWidth: 1020, minHeight: 668)
        .coordinateSpace(name: "OpenzipSpace")
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowChromeConfigurator().frame(width: 0, height: 0))
        .onAppear { store.applyWindowDefaults() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            store.dismissHoverPreview()
        }
        .buttonBorderShape(.capsule)
        .animation(.easeOut(duration: 0.18), value: dropTargeted)
        .animation(.easeOut(duration: 0.2), value: store.operation != nil)
        .animation(.easeOut(duration: 0.2), value: store.notice != nil)
        .animation(.easeOut(duration: 0.15), value: store.hoverPreview?.id)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted, perform: handleDrop)
        .sheet(item: $store.passwordPrompt) { prompt in
            PasswordSheet(prompt: prompt)
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showCreateSheet) {
            CreateArchiveSheet()
                .environmentObject(store)
        }
        .onOpenURL { url in
            if url.isFileURL {
                store.open(url)
            } else {
                ExtensionActionRouter.handle(url, store: store)
            }
        }
        .alert(item: $store.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("好")))
        }
    }

    private var dropText: String {
        guard store.listing != nil else { return "松手打开压缩包" }
        return store.canEditCurrentArchive ? "松手添加到压缩包" : "松手打开另一个压缩包"
    }

    private var dropSymbol: String {
        guard store.listing != nil else { return "arrow.down.doc.fill" }
        return store.canEditCurrentArchive ? "plus" : "arrow.down.doc.fill"
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        DroppedFileLoader.load(from: providers) { urls in
            guard !urls.isEmpty else { return }
            if store.isBusy {
                store.alert = AppAlert(title: "先完成当前任务", message: "压缩或解压完成后，再把文件拖进来。")
                return
            }
            if store.listing != nil {
                if store.canEditCurrentArchive {
                    store.addDroppedURLs(urls)
                } else if urls.count == 1 {
                    store.open(urls[0])
                } else {
                    store.alert = AppAlert(title: "这个压缩包当前是只读的", message: "可以一次拖入一个压缩包来打开；添加文件需要 ZIP 或 7Z。")
                }
            } else {
                store.open(urls[0])
            }
        }
        return true
    }
}

/// Title row on the real native window. The traffic lights, archive identity,
/// glass controls and inspector title share one horizontal axis with clear
/// space above them. The toolbar ends above the browser pane so the tinted
/// inspector keeps its own quiet header area.
@MainActor
struct OpenzipTopBar: View {
    @ObservedObject var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let compact = isCompact(for: proxy.size.width)
            HStack(spacing: 0) {
                identity(compact: compact)

                Spacer(minLength: 12)

                if let listing = store.listing {
                    archiveActions(listing, spacing: compact ? 6 : InterfaceMetrics.toolbarSpacing)
                }
            }
            .padding(.leading, InterfaceMetrics.nativeControlsClearance)
            .padding(.trailing, trailingInset)
            .frame(
                width: proxy.size.width,
                height: InterfaceMetrics.controlDiameter
            )
            .padding(.top, InterfaceMetrics.toolbarRowTopInset)
            .frame(width: proxy.size.width, height: InterfaceMetrics.topBarHeight, alignment: .top)
            .background {
                // The inspector's header shares this band. Leave its column
                // uncovered so its close button receives the click.
                WindowDragView()
                    .padding(.trailing, inspectorDragExclusion)
            }
        }
        .frame(height: InterfaceMetrics.topBarHeight)
        .animation(.snappy(duration: 0.24), value: store.inspectorVisible)
    }

    /// At the minimum window width the inspector leaves a narrow header; the
    /// title and control gaps tighten slightly so the full archive name stays
    /// readable without moving the controls over the inspector header.
    private func isCompact(for width: CGFloat) -> Bool {
        store.listing != nil && store.inspectorVisible && width < 1080
    }

    private var inspectorDragExclusion: CGFloat {
        guard store.listing != nil, store.inspectorVisible else { return 0 }
        return InterfaceMetrics.inspectorWidth + InterfaceMetrics.inspectorInset
    }

    private var trailingInset: CGFloat {
        guard store.listing != nil else { return 0 }
        guard store.inspectorVisible else { return InterfaceMetrics.topBarTrailingInset }
        return InterfaceMetrics.inspectorInset
            + InterfaceMetrics.inspectorWidth
            + InterfaceMetrics.toolbarToInspectorGap
    }

    @ViewBuilder
    private func identity(compact: Bool) -> some View {
        if store.listing != nil {
            Text(store.rootArchiveName)
                .font(.system(size: compact ? 15 : 17, weight: .bold))
                .foregroundStyle(Color.primary.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(store.rootArchiveName)
                .accessibilityLabel(store.rootArchiveName)
        } else {
            Text("Openzip")
                .font(.system(size: 18, weight: .bold, design: .rounded))
        }
    }

    private func archiveActions(_ listing: ArchiveListing, spacing: CGFloat) -> some View {
        let diameter = InterfaceMetrics.controlDiameter
        return GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) {
                IconButton(symbol: "house", help: "返回首页", diameter: diameter, disabled: store.isBusy) {
                    store.returnToHome()
                }
                ViewModeSwitch(selection: $store.viewMode)

                IconButton(symbol: "magnifyingglass", help: "搜索压缩包（⌘F）", diameter: diameter, disabled: store.isBusy) {
                    NotificationCenter.default.post(name: .focusArchiveSearch, object: nil)
                }
                IconButton(
                    symbol: "plus",
                    help: store.canEditCurrentArchive ? "添加文件到压缩包" : (store.archiveTrail.isEmpty ? "当前归档暂为只读" : "嵌套压缩包暂为只读"),
                    diameter: diameter,
                    disabled: !store.canEditCurrentArchive || store.isBusy
                ) {
                    store.addFilesToArchive()
                }
                IconButton(symbol: "arrow.down.to.line.compact", help: "全部解压（⌘E）", diameter: diameter, disabled: store.isBusy) {
                    store.extractAll()
                }
                IconButton(symbol: "sidebar.right", help: store.inspectorVisible ? "隐藏检查器" : "显示检查器", diameter: diameter) {
                    store.inspectorVisible.toggle()
                }

                Menu {
                    Button("全部解压…") { store.extractAll() }
                    Button("解压所选项目…") { store.extractSelected() }
                        .disabled(store.selection.isEmpty)
                    Divider()
                    if store.canEditCurrentArchive {
                        Button("添加文件…") { store.addFilesToArchive() }
                        Button("移除所选项目…") { store.requestRemoveSelected() }
                            .disabled(store.selection.isEmpty)
                        Divider()
                    }
                    Button("在访达中显示原压缩包") { store.reveal(store.rootArchiveURL ?? listing.url) }
                    Button("关闭压缩包") { store.closeArchive() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: diameter * 0.4, weight: .semibold))
                        .frame(width: diameter, height: diameter)
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .glassEffect(.regular.interactive(), in: Circle())
                .overlay {
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.40 : 0.82),
                                Color.white.opacity(0.08),
                                Color.white.opacity(colorScheme == .dark ? 0.14 : 0.34),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.10), radius: 5, y: 2)
                .help("更多操作")
                .accessibilityLabel("更多操作")
            }
            .fixedSize()
        }
    }
}

/// Two 36 pt hit areas share one 72 × 36 pt glass capsule. The selected
/// indicator is an inset 32 pt disc: concentric with the capsule's end arc,
/// with 2 pt of track visible on every side and no shadow outside the track.
private struct ViewModeSwitch: View {
    @Binding var selection: BrowserViewMode

    var body: some View {
        HStack(spacing: 0) {
            segment(.list, symbol: "list.bullet", help: "列表视图（⌘1）")
            segment(.icons, symbol: "square.grid.2x2", help: "图标视图（⌘2）")
            segment(.columns, symbol: "rectangle.split.3x1", help: "分栏视图（⌘3）")
        }
        .glassEffect(.regular, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.9), Color.white.opacity(0.2), Color.primary.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        }
        .shadow(color: Color.black.opacity(0.08), radius: 6, y: 2)
        .fixedSize()
    }

    private func segment(_ mode: BrowserViewMode, symbol: String, help: String) -> some View {
        let isSelected = selection == mode
        let slotDiameter = InterfaceMetrics.controlDiameter
        let indicatorDiameter = InterfaceMetrics.insetControlDiameter
        return Button {
            selection = mode
        } label: {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.brandLight, Color.brandFill],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            Circle().strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.8
                            )
                        }
                        .frame(width: indicatorDiameter, height: indicatorDiameter)
                        .shadow(color: Color.black.opacity(0.16), radius: 1.5, y: 0.5)
                }
                Image(systemName: symbol)
                    .font(.system(size: slotDiameter * 0.4, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.56))
            }
            .frame(width: slotDiameter, height: slotDiameter)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct KeyEventMonitor: NSViewRepresentable {
    final class MonitorView: NSView {
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                installMonitor()
            } else {
                removeMonitor()
            }
        }

        private func installMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                let store = ArchiveStore.shared
                if event.keyCode == 53, store.isQuickPreviewPresented {
                    Task { @MainActor in store.dismissQuickPreview() }
                    return nil
                }
                let blockedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
                if event.keyCode == 49,
                   event.modifierFlags.intersection(blockedModifiers).isEmpty,
                   !(window.firstResponder is NSTextView),
                   store.selectedEntries.count == 1,
                   store.selectedEntries.first?.isDirectory == false {
                    Task { @MainActor in store.toggleQuickPreview() }
                    return nil
                }
                if (event.keyCode == 36 || event.keyCode == 76),
                   event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                   !(window.firstResponder is NSTextView),
                   store.selectedEntries.count == 1,
                   let entry = store.selectedEntries.first {
                    Task { @MainActor in
                        store.handleDoubleClick(entry, inSearch: store.isSearching)
                    }
                    return nil
                }
                return event
            }
        }

        private func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit { removeMonitor() }
    }

    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ nsView: MonitorView, context: Context) {}
}
