import Foundation

/// A purpose-first creation preset. Each preset only supplies starting values;
/// every format, compression and protection control remains editable.
public enum ArchivePurpose: String, CaseIterable, Identifiable, Sendable {
    case universal
    case windows
    case mac
    case linux
    case smallest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .universal: return "通用分享"
        case .windows: return "Windows 用户"
        case .mac: return "Mac 之间传递"
        case .linux: return "Linux 与服务器"
        case .smallest: return "尽可能小"
        }
    }

    public var shortDetail: String {
        switch self {
        case .universal: return "兼顾兼容与效率"
        case .windows: return "优化跨平台使用"
        case .mac: return "保留 macOS 辅助文件"
        case .linux: return "适合 Unix 目录归档"
        case .smallest: return "优先减小压缩包体积"
        }
    }

    public var detail: String {
        switch self {
        case .universal: return "标准 ZIP，兼容大多数系统，采用均衡压缩。"
        case .windows: return "标准 ZIP，过滤 macOS 辅助文件，并检查 Windows 不允许的文件名。"
        case .mac: return "标准 ZIP，保留资源分支和 macOS 辅助文件，适合在 Mac 之间传递。"
        case .linux: return "TAR.GZ，过滤 macOS 辅助文件，适合 Linux 与 Unix 服务器。"
        case .smallest: return "7Z 极限压缩，优先减小体积，文件较多时可能需要更长时间。"
        }
    }

    public var symbol: String {
        switch self {
        case .universal: return "arrow.up.right.circle.fill"
        case .windows: return "square.grid.2x2.fill"
        case .mac: return "macwindow"
        case .linux: return "server.rack"
        case .smallest: return "arrow.down.right.and.arrow.up.left"
        }
    }

    public var recommendedFormat: CreatedArchiveFormat {
        switch self {
        case .universal, .windows, .mac: return .zip
        case .linux: return .tarGzip
        case .smallest: return .sevenZip
        }
    }

    public var recommendedLevel: CompressionLevel {
        switch self {
        case .universal, .windows, .linux: return .balanced
        case .mac: return .fast
        case .smallest: return .maximum
        }
    }

    public var excludesMacMetadata: Bool {
        self != .mac
    }

    public var checksWindowsNames: Bool {
        self == .windows
    }
}

public enum ArchiveMetadataPolicy {
    /// Finder metadata sidecars and OS housekeeping entries that are noise for
    /// other platforms. The Mac preset deliberately keeps these files.
    public static let excludedPatterns: [String] = [
        ".DS_Store", "._*", "__MACOSX", ".Spotlight-V100", ".Trashes", ".fseventsd",
        ".TemporaryItems", ".DocumentRevisions-V100", ".VolumeIcon.icns", "Thumbs.db", "desktop.ini"
    ]
}

public struct WindowsFilenameIssue: Sendable, Identifiable, Equatable {
    public let path: String
    public let reason: String
    public var id: String { path + "\u{1F}" + reason }

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

public struct WindowsFilenameReport: Sendable {
    public let issues: [WindowsFilenameIssue]
    public let totalIssueCount: Int
    public let checkedCount: Int
}

public enum WindowsFilenameCompatibility {
    private static let reservedNames: Set<String> = {
        var names: Set<String> = ["CON", "PRN", "AUX", "NUL"]
        for number in 1...9 {
            names.insert("COM\(number)")
            names.insert("LPT\(number)")
        }
        return names
    }()

    public static func check(urls: [URL]) -> WindowsFilenameReport {
        var issues: [WindowsFilenameIssue] = []
        var total = 0
        var checked = 0
        let fileManager = FileManager.default

        func inspect(_ item: URL, relativePath: String) {
            checked += 1
            let components = relativePath.split(separator: "/").map(String.init)
            for component in components {
                if let reason = issue(forComponent: component) {
                    total += 1
                    if issues.count < 40 {
                        issues.append(WindowsFilenameIssue(path: relativePath, reason: reason))
                    }
                    return
                }
            }
        }

        for source in urls {
            let normalized = source.standardizedFileURL
            let name = normalized.lastPathComponent
            inspect(normalized, relativePath: name)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: normalized.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let base = normalized.path
            if let enumerator = fileManager.enumerator(at: normalized, includingPropertiesForKeys: [.isDirectoryKey], options: [], errorHandler: { _, _ in true }) {
                for case let child as URL in enumerator {
                    let childPath = child.standardizedFileURL.path
                    let relative: String
                    if childPath.hasPrefix(base + "/") {
                        relative = name + "/" + String(childPath.dropFirst(base.count + 1))
                    } else {
                        relative = name + "/" + child.lastPathComponent
                    }
                    inspect(child, relativePath: relative)
                }
            }
        }
        return WindowsFilenameReport(issues: issues, totalIssueCount: total, checkedCount: checked)
    }

    static func issue(forComponent raw: String) -> String? {
        let component = raw
        guard !component.isEmpty else { return "文件名为空" }
        if let invalid = component.first(where: { character in
            if let scalar = character.unicodeScalars.first, scalar.value < 0x20 { return true }
            return "<>:\"|?*".contains(character)
        }) {
            if let scalar = invalid.unicodeScalars.first, scalar.value < 0x20 {
                return "包含 Windows 不允许的控制字符（U+\(String(format: "%04X", scalar.value))）"
            }
            return "包含 Windows 不允许的字符“\(invalid)”"
        }
        if component.hasSuffix(" ") { return "以空格结尾，Windows 会自动去掉它" }
        if component.hasSuffix(".") { return "以句点结尾，Windows 可能会拒绝这个名称" }
        if component.utf16.count > 255 { return "文件名超过 Windows 的 255 个字符上限" }
        let stem = component.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? component
        let candidate = stem.trimmingCharacters(in: .whitespaces).uppercased()
        if reservedNames.contains(candidate) {
            return "“\(stem)”是 Windows 保留的设备名"
        }
        return nil
    }
}
