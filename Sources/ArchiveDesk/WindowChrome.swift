import AppKit
import SwiftUI

/// Uses the real NSWindow as the window shell. AppKit supplies the rounded
/// silhouette, shadow, dragging, hiding and minimization; SwiftUI only paints
/// the contents inside it. An empty unified native toolbar gives the window a
/// 52 pt titlebar with its traffic lights natively centred at y=26, on the
/// same axis as the SwiftUI title row.
struct WindowChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> ChromeView { ChromeView() }

    func updateNSView(_ nsView: ChromeView, context: Context) {
        nsView.applyChrome()
    }

    final class ChromeView: NSView {
        private var observesFullScreen = false

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyChrome()
            DispatchQueue.main.async { [weak self] in self?.applyChrome() }
        }

        func applyChrome() {
            guard let window else { return }
            AppCoordinator.shared.registerMainWindow(window)
            observeFullScreenIfNeeded(window)
            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "Openzip.Titlebar")
                toolbar.displayMode = .iconOnly
                toolbar.allowsUserCustomization = false
                toolbar.autosavesConfiguration = false
                window.toolbar = toolbar
                window.toolbarStyle = .unified
            }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            applyWindowCurve(to: window)
        }

        private func observeFullScreenIfNeeded(_ window: NSWindow) {
            guard !observesFullScreen else { return }
            observesFullScreen = true
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(fullScreenModeDidChange(_:)), name: NSWindow.didEnterFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(fullScreenModeDidChange(_:)), name: NSWindow.didExitFullScreenNotification, object: window)
        }

        @objc private func fullScreenModeDidChange(_ notification: Notification) {
            applyChrome()
        }

        private func applyWindowCurve(to window: NSWindow) {
            window.isOpaque = false
            window.backgroundColor = .clear
            guard let hostingView = window.contentView else { return }
            guard !window.styleMask.contains(.fullScreen) else {
                window.invalidateShadow()
                return
            }
            let radius = InterfaceMetrics.windowCornerRadius

            // Resize the actual window surface so its native border and shadow
            // resolve from the same 32 pt contour as the SwiftUI content. A
            // CALayer-only clip leaves the old, sharper system frame visible
            // underneath as a second ring at all four corners.
            window.hasShadow = true
            if setNativeWindowRadius(radius, on: window) {
                window.invalidateShadow()
                return
            }

            // Compatibility fallback if a future AppKit removes that native
            // setter: suppress the old-contour shadow and clip both layers.
            window.hasShadow = false
            let corners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            for target in [hostingView, hostingView.superview].compactMap({ $0 }) {
                target.wantsLayer = true
                guard let layer = target.layer else { continue }
                layer.cornerCurve = .continuous
                layer.cornerRadius = radius
                layer.maskedCorners = corners
                layer.masksToBounds = true
            }
            window.invalidateShadow()
        }

        /// NSWindow resolves its frame path, shadow and hit shape from this
        /// native radius. Available on the macOS 27 deployment target; the
        /// caller checks `responds(to:)` and has a shadowless clipped fallback.
        private func setNativeWindowRadius(_ radius: CGFloat, on window: NSWindow) -> Bool {
            let selector = NSSelectorFromString("_setCornerRadius:")
            guard window.responds(to: selector) else { return false }
            typealias SetRadius = @convention(c) (AnyObject, Selector, CGFloat) -> Void
            let implementation = window.method(for: selector)
            unsafeBitCast(implementation, to: SetRadius.self)(window, selector, radius)
            return true
        }
    }
}
