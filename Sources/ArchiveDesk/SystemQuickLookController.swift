import AppKit
import QuickLookUI

/// Presents the extracted temporary file in the real macOS Quick Look panel.
/// Openzip only supplies the file and remembers whether a preview was requested;
/// the system owns rendering and keyboard handling inside the panel.
@MainActor
final class SystemQuickLookController: NSObject, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var previewURL: URL?
    var onDismiss: (() -> Void)?

    var isPresented: Bool {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else {
            return false
        }
        return panel.isVisible && previewURL != nil
    }

    func present(url: URL) {
        guard let panel = QLPreviewPanel.shared() else { return }
        previewURL = url
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else {
            previewURL = nil
            return
        }
        panel.orderOut(nil)
        previewURL = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
        previewURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> any QLPreviewItem {
        guard let previewURL else {
            return NSURL(fileURLWithPath: "/")
        }
        return previewURL as NSURL
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? QLPreviewPanel, panel === QLPreviewPanel.shared() else { return }
        previewURL = nil
        onDismiss?()
    }
}
