import AppKit
import QuickLookUI
import SwiftUI

@objc(PreviewViewController)
final class PreviewViewController: NSViewController, QLPreviewingController {
    private let model = QuickLookModel()

    override func loadView() {
        let hosting = NSHostingView(rootView: QuickLookRootView(model: model))
        hosting.frame = NSRect(x: 0, y: 0, width: 980, height: 660)
        view = hosting
        preferredContentSize = NSSize(width: 980, height: 660)
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        model.open(url)
        handler(nil)
    }
}
