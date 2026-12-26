import Foundation

/// Where a Finder drag dropped on the Openzip menu bar icon should land.
public enum MenuBarDropRoute: Equatable, Sendable {
    /// A single archive opens in the Mini window, ready to browse and extract.
    case openArchive(url: URL, kind: ArchiveKind)
    /// Folders, ordinary files and multi-item drags are kept in the file box.
    case fileBox([URL])

    public static func resolve(_ urls: [URL]) -> MenuBarDropRoute? {
        let candidates = urls.filter(\.isFileURL).map(\.standardizedFileURL)
        guard let first = candidates.first else { return nil }
        if candidates.count == 1, !isDirectory(first) {
            let kind = ArchiveKind.detect(from: first)
            if kind != .other {
                return .openArchive(url: first, kind: kind)
            }
        }
        return .fileBox(candidates)
    }

    /// A folder that happens to be named `backup.zip` is still a folder.
    private static func isDirectory(_ url: URL) -> Bool {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return false }
        return directory.boolValue
    }
}
