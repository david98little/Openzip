import ArchiveCore
import Foundation

enum FlowIntent: Equatable {
    case extract
    case openFolder
    case openArchive
    case installFonts
    case installApps

    var primaryTitle: String {
        switch self {
        case .extract: return "解压"
        case .openFolder: return "打开文件夹"
        case .openArchive: return "打开压缩包"
        case .installFonts: return "安装字体"
        case .installApps: return "安装应用"
        }
    }

    var primarySymbol: String {
        switch self {
        case .extract: return "bolt.fill"
        case .openFolder: return "folder.fill"
        case .openArchive: return "shippingbox.fill"
        case .installFonts: return "textformat"
        case .installApps: return "arrow.down.app.fill"
        }
    }
}

/// Decides the next useful step from the selected archive entries. Pure and
/// deterministic so mixed selections keep the predictable extract action.
enum FlowActionPlanner {
    static let fontExtensions: Set<String> = ["ttf", "otf", "ttc", "otc", "dfont"]

    static func isFont(_ entry: ArchiveEntry) -> Bool {
        !entry.isDirectory && fontExtensions.contains(entry.fileExtension)
    }

    static func isApplication(_ entry: ArchiveEntry) -> Bool {
        entry.name.lowercased().hasSuffix(".app")
    }

    static func intent(for entries: [ArchiveEntry]) -> FlowIntent {
        guard !entries.isEmpty else { return .extract }
        let fileEntries = entries.filter { !$0.isDirectory }
        if !fileEntries.isEmpty, fileEntries.count == entries.count, entries.allSatisfy(isFont) {
            return .installFonts
        }
        if entries.allSatisfy(isApplication) {
            return .installApps
        }
        if entries.count == 1, let entry = entries.first {
            if entry.isDirectory { return .openFolder }
            if ArchiveKind.detect(from: URL(fileURLWithPath: entry.name)) != .other { return .openArchive }
        }
        return .extract
    }
}

enum ApplicationKitPaths {
    static var userApplications: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    static var userFonts: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Fonts", isDirectory: true)
    }
}
