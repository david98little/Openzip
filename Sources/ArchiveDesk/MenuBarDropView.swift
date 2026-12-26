import AppKit
import ArchiveCore
import UniformTypeIdentifiers

/// Transparent overlay that turns the status item button into a Finder drop
/// target. `hitTest` returns nil so clicks still open the normal status menu;
/// AppKit routes drag sessions to registered views independently of hit testing.
@MainActor
final class MenuBarDropView: NSView {
    var onRouteChange: ((MenuBarDropRoute) -> Void)?
    var onRouteEnd: (() -> Void)?
    var onDrop: ((MenuBarDropRoute) -> Void)?

    private var route: MenuBarDropRoute?
    private var watchdog: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
        layer?.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var wantsPeriodicDraggingUpdates: Bool { true }


    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let route = Self.route(from: sender.draggingPasteboard) else { return [] }
        self.route = route
        onRouteChange?(route)
        refreshWatchdog()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let current = Self.route(from: sender.draggingPasteboard) else {
            finishTracking()
            return []
        }
        if current != route {
            route = current
            onRouteChange?(current)
        }
        refreshWatchdog()
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        finishTracking()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        Self.route(from: sender.draggingPasteboard) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let route = Self.route(from: sender.draggingPasteboard) else {
            finishTracking()
            return false
        }
        watchdog?.cancel()
        watchdog = nil
        self.route = nil
        onDrop?(route)
        return true
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        finishTracking()
    }

    private static func route(from pasteboard: NSPasteboard) -> MenuBarDropRoute? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
        return MenuBarDropRoute.resolve(urls)
    }

    private func finishTracking() {
        watchdog?.cancel()
        watchdog = nil
        guard route != nil else { return }
        route = nil
        onRouteEnd?()
    }

    /// Periodic updates keep resetting this deadline; if a drop session ends
    /// without an exit callback, the preview still closes on its own.
    private func refreshWatchdog() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.finishTracking()
        }
    }
}
