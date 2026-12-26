import AppKit
import ArchiveCore
import Foundation

enum ExtensionActionRequest {
    case open(URL)
    case extractHere(URL)
    case extractTo(URL)
    case compress([URL], CreatedArchiveFormat)

    init?(url: URL) {
        guard url.scheme?.lowercased() == "openzip",
              url.host?.lowercased() == "action",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let action = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let paths = (components.queryItems ?? [])
            .filter { $0.name == "path" }
            .compactMap(\.value)
            .filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: $0) }
        guard let first = paths.first else { return nil }

        switch action {
        case "open":
            self = .open(first)
        case "extract-here":
            self = .extractHere(first)
        case "extract-to":
            self = .extractTo(first)
        case "compress-zip":
            self = .compress(paths, .zip)
        case "compress-7z":
            self = .compress(paths, .sevenZip)
        default:
            return nil
        }
    }
}

@MainActor
enum ExtensionActionRouter {
    private static var lastHandledURL: URL?
    private static var lastHandledAt = Date.distantPast

    static func handle(_ url: URL, store: ArchiveStore) {
        let now = Date()
        if lastHandledURL == url, now.timeIntervalSince(lastHandledAt) < 0.75 {
            return
        }
        lastHandledURL = url
        lastHandledAt = now
        guard let request = ExtensionActionRequest(url: url) else {
            store.alert = AppAlert(title: "无法识别访达操作", message: "请从访达右键菜单重新选择 Openzip 操作。")
            return
        }
        switch request {
        case .open(let url):
            store.open(url)
        case .extractHere(let url):
            store.extractFromFinder(url, chooseDestination: false)
        case .extractTo(let url):
            store.extractFromFinder(url, chooseDestination: true)
        case .compress(let urls, let format):
            store.compressFromFinder(urls, format: format)
        }
    }
}
