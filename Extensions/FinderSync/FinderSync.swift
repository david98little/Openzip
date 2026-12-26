import AppKit
import ArchiveCore
import FinderSync
import Foundation

@objc(FinderSync)
final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems else { return nil }
        let urls = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !urls.isEmpty else { return nil }
        let paths = urls.map(\.path)
        let menu = NSMenu(title: "Openzip")

        if urls.count == 1, let url = urls.first, isArchive(url) {
            let folderName = extractionFolderName(for: url)
            menu.addItem(menuItem("用 Openzip 打开", action: #selector(openArchive(_:)), paths: paths))
            menu.addItem(.separator())
            menu.addItem(menuItem("用 Openzip 解压到“\(folderName)”", action: #selector(extractHere(_:)), paths: paths))
            menu.addItem(menuItem("用 Openzip 解压到…", action: #selector(extractTo(_:)), paths: paths))
        } else {
            menu.addItem(menuItem("用 Openzip 压缩为 ZIP", action: #selector(compressZIP(_:)), paths: paths))
            menu.addItem(menuItem("用 Openzip 压缩为 7Z", action: #selector(compress7Z(_:)), paths: paths))
        }
        return menu
    }

    private func menuItem(_ title: String, action: Selector, paths: [String]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = paths
        return item
    }

    private func isArchive(_ url: URL) -> Bool {
        ArchiveKind.detect(from: url) != .other
    }

    private func extractionFolderName(for url: URL) -> String {
        let kind = ArchiveKind.detect(from: url)
        var stem = url.deletingPathExtension().lastPathComponent
        if kind.isCompressedTar, stem.lowercased().hasSuffix(".tar") {
            stem = String(stem.dropLast(4))
        }
        return stem.isEmpty ? "解压文件" : stem
    }

    private func paths(from sender: NSMenuItem) -> [String] {
        if let represented = sender.representedObject as? [String], !represented.isEmpty {
            return represented
        }
        return (FIFinderSyncController.default().selectedItemURLs() ?? []).map(\.path)
    }

    private func send(_ action: String, paths: [String]) {
        guard !paths.isEmpty else { return }
        var components = URLComponents()
        components.scheme = "openzip"
        components.host = "action"
        components.path = "/" + action
        components.queryItems = paths.map { URLQueryItem(name: "path", value: $0) }
        guard let url = components.url else { return }
        _ = NSWorkspace.shared.open(url)
    }

    @objc private func openArchive(_ sender: NSMenuItem) {
        send("open", paths: paths(from: sender))
    }

    @objc private func extractHere(_ sender: NSMenuItem) {
        send("extract-here", paths: paths(from: sender))
    }

    @objc private func extractTo(_ sender: NSMenuItem) {
        send("extract-to", paths: paths(from: sender))
    }

    @objc private func compressZIP(_ sender: NSMenuItem) {
        send("compress-zip", paths: paths(from: sender))
    }

    @objc private func compress7Z(_ sender: NSMenuItem) {
        send("compress-7z", paths: paths(from: sender))
    }
}
