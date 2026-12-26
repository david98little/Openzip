import AppKit
import ArchiveCore
import SwiftUI

struct HoverFrameReader: View {
    @Binding var frame: CGRect

    var body: some View {
        GeometryReader { proxy in
            let current = proxy.frame(in: .named("OpenzipSpace"))
            Color.clear
                .onAppear { frame = current }
                .onChange(of: current) { _, updated in frame = updated }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Bridges the hover state to one non-activating, mouse-transparent panel.
/// The panel only reads the pointer's current screen position while visible;
/// it never posts events, captures the pointer, or takes keyboard focus.
struct HoverPreviewPresenter: NSViewRepresentable {
    let state: HoverPreviewState?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.apply(state: state, hostWindow: nsView.window)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.dismiss()
    }

    @MainActor
    final class Coordinator: NSObject {
        private var panel: HoverPreviewPanel?
        private var hostingView: NSHostingView<HoverPreviewPanelContent>?
        private var currentStateID: String?
        private var currentSize: CGSize = .zero
        private var currentScreen: NSScreen?
        private var preferredSide: HoverPreviewSide = .right
        private var pointerTimer: Timer?

        func apply(state: HoverPreviewState?, hostWindow: NSWindow?) {
            guard let state else {
                dismiss()
                return
            }
            guard NSApp.isActive else {
                dismiss()
                return
            }
            if let panel, panel.isVisible, currentStateID == state.id { return }
            dismiss()
            present(state, hostWindow: hostWindow)
        }

        private func present(_ state: HoverPreviewState, hostWindow: NSWindow?) {
            let cursor = NSEvent.mouseLocation
            guard let screen = screen(containing: cursor) ?? hostWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else {
                return
            }
            let preferredSize = HoverPreviewLayout.cardSize(
                for: state.payload,
                fileURL: state.fileURL,
                screenVisibleSize: screen.visibleFrame.size
            )
            preferredSide = .right
            let placement = HoverPreviewLayout.placement(
                cardSize: preferredSize,
                cursor: cursor,
                visibleFrame: screen.visibleFrame,
                preferredSide: preferredSide
            )
            preferredSide = placement.side
            let size = placement.size
            let panel = HoverPreviewPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.isMovableByWindowBackground = false
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = true
            panel.animationBehavior = .none
            panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
            panel.level = .floating
            panel.titleVisibility = .hidden

            let hosting = NSHostingView(rootView: HoverPreviewPanelContent(state: state))
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.autoresizingMask = [.width, .height]
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = hosting

            panel.setFrame(NSRect(origin: placement.origin, size: size), display: false)
            panel.orderFrontRegardless()

            self.panel = panel
            self.hostingView = hosting
            currentStateID = state.id
            currentSize = preferredSize
            currentScreen = screen

            let timer = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(pointerTick(_:)), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            pointerTimer = timer
        }

        @objc private func pointerTick(_ timer: Timer) {
            guard let panel, panel.isVisible, NSApp.isActive else {
                dismiss()
                return
            }
            let cursor = NSEvent.mouseLocation
            let screen = screen(containing: cursor) ?? currentScreen
            guard let screen else { return }
            currentScreen = screen
            let placement = HoverPreviewLayout.placement(
                cardSize: currentSize,
                cursor: cursor,
                visibleFrame: screen.visibleFrame,
                preferredSide: preferredSide
            )
            preferredSide = placement.side
            let frame = panel.frame
            if abs(frame.width - placement.size.width) > 0.25 || abs(frame.height - placement.size.height) > 0.25 {
                panel.setFrame(NSRect(origin: placement.origin, size: placement.size), display: true)
            } else if abs(frame.origin.x - placement.origin.x) > 0.25 || abs(frame.origin.y - placement.origin.y) > 0.25 {
                panel.setFrameOrigin(placement.origin)
            }
        }

        private func screen(containing point: NSPoint) -> NSScreen? {
            NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
        }

        func dismiss() {
            pointerTimer?.invalidate()
            pointerTimer = nil
            panel?.orderOut(nil)
            panel?.contentView = nil
            panel = nil
            hostingView = nil
            currentStateID = nil
            currentSize = .zero
            currentScreen = nil
        }
    }
}

private final class HoverPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct HoverPreviewPanelContent: View {
    let state: HoverPreviewState

    var body: some View {
        HoverPreviewCard(state: state)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HoverPreviewCard: View {
    let state: HoverPreviewState
    @Environment(\.colorScheme) private var colorScheme
    private let radius: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                FileGlyph(entry: state.entry, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.entry.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(Formatters.fileSize(state.entry.size)) · 悬停预览")
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Image(systemName: "eye")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.brand.opacity(0.78))
                    .frame(width: 25, height: 25)
                    .background(Color.brand.opacity(colorScheme == .dark ? 0.17 : 0.095), in: Circle())
            }
            .padding(.horizontal, 13)
            .frame(height: HoverPreviewLayout.headerHeight)

            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .frame(height: HoverPreviewLayout.hairlineHeight)

            previewBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(colorScheme == .dark ? 0.022 : 0.10))
        }
        .background(AppBackground())
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.34), Color.white.opacity(0.07), Color.white.opacity(0.13)]
                            : [Color.white.opacity(0.96), Color.white.opacity(0.42), Color.black.opacity(0.075)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var previewBody: some View {
        if case .quickLook(let url) = state.payload {
            QuickLookPageView(url: url, padding: 8)
        } else {
            RichPreviewView(payload: state.payload, isLoading: false, allowsInteraction: false, density: .compact)
        }
    }
}
