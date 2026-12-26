import Foundation

public enum ArchiveKind: String, Codable, Sendable, CaseIterable {
    case zip
    case sevenZip
    case rar
    case tar
    case tarGzip
    case tarBzip2
    case tarXz
    case gzip
    case bzip2
    case xz
    case diskImage
    case other

    public static func detect(from url: URL) -> ArchiveKind {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()

        if ext == "001" {
            if name.hasSuffix(".zip.001") { return .zip }
            if name.hasSuffix(".7z.001") { return .sevenZip }
            if name.hasSuffix(".rar.001") { return .rar }
        }

        let compound: [(String, ArchiveKind)] = [
            (".tar.gz", .tarGzip), (".taz", .tarGzip), (".tgz", .tarGzip),
            (".tar.bz2", .tarBzip2), (".tbz2", .tarBzip2), (".tbz", .tarBzip2),
            (".tar.xz", .tarXz), (".txz", .tarXz)
        ]
        if let match = compound.first(where: { name.hasSuffix($0.0) }) {
            return match.1
        }

        switch ext {
        case "zip", "zipx", "jar", "war", "apk", "epub", "itz": return .zip
        case "7z": return .sevenZip
        case "rar", "cbr": return .rar
        case "tar": return .tar
        case "gz", "gzip": return .gzip
        case "bz2", "bzip2": return .bzip2
        case "xz", "lzma", "lz": return .xz
        case "dmg", "iso", "img": return .diskImage
        default: return .other
        }
    }

    public var title: String {
        switch self {
        case .zip: return "ZIP 压缩包"
        case .sevenZip: return "7Z 压缩包"
        case .rar: return "RAR 压缩包"
        case .tar: return "TAR 归档"
        case .tarGzip: return "TAR.GZ 压缩包"
        case .tarBzip2: return "TAR.BZ2 压缩包"
        case .tarXz: return "TAR.XZ 压缩包"
        case .gzip: return "GZIP 文件"
        case .bzip2: return "BZIP2 文件"
        case .xz: return "XZ 文件"
        case .diskImage: return "磁盘映像"
        case .other: return "归档文件"
        }
    }

    public var shortLabel: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7Z"
        case .rar: return "RAR"
        case .tar: return "TAR"
        case .tarGzip: return "TGZ"
        case .tarBzip2: return "TBZ"
        case .tarXz: return "TXZ"
        case .gzip: return "GZ"
        case .bzip2: return "BZ2"
        case .xz: return "XZ"
        case .diskImage: return "IMG"
        case .other: return "ARC"
        }
    }

    public var isCompressedTar: Bool {
        self == .tarGzip || self == .tarBzip2 || self == .tarXz
    }

    public var accent: ArchiveAccent {
        switch self {
        case .zip, .sevenZip: return .violet
        case .rar: return .rose
        case .tar, .tarGzip, .tarBzip2, .tarXz: return .amber
        case .gzip, .bzip2, .xz: return .sky
        case .diskImage: return .graphite
        case .other: return .sky
        }
    }
}

public enum ArchiveAccent: String, Sendable {
    case violet, rose, amber, sky, graphite
}

public struct ArchiveEntry: Identifiable, Hashable, Sendable {
    public let path: String
    public let rawPath: String
    public let name: String
    public let parentPath: String
    public let isDirectory: Bool
    public let size: UInt64
    public let packedSize: UInt64?
    public let modified: Date?
    public let crc: String?
    public let method: String?
    public let encrypted: Bool
    public let isUnsafe: Bool
    public let isSynthetic: Bool

    public init(
        path: String,
        rawPath: String? = nil,
        name: String? = nil,
        parentPath: String? = nil,
        isDirectory: Bool = false,
        size: UInt64 = 0,
        packedSize: UInt64? = nil,
        modified: Date? = nil,
        crc: String? = nil,
        method: String? = nil,
        encrypted: Bool = false,
        isUnsafe: Bool = false,
        isSynthetic: Bool = false
    ) {
        self.path = path
        self.rawPath = rawPath ?? path
        self.name = name ?? (path as NSString).lastPathComponent
        if let parentPath {
            self.parentPath = parentPath
        } else if let slash = path.lastIndex(of: "/") {
            self.parentPath = String(path[..<slash])
        } else {
            self.parentPath = ""
        }
        self.isDirectory = isDirectory
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.crc = crc
        self.method = method
        self.encrypted = encrypted
        self.isUnsafe = isUnsafe
        self.isSynthetic = isSynthetic
    }

    public var id: String { path }

    public var fileExtension: String {
        isDirectory ? "" : (name as NSString).pathExtension.lowercased()
    }

    public var searchText: String {
        path.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

public struct ArchiveListing: Sendable {
    public let url: URL
    public let kind: ArchiveKind
    public let entries: [ArchiveEntry]
    public let sourceTarURL: URL?

    public init(url: URL, kind: ArchiveKind, entries: [ArchiveEntry], sourceTarURL: URL? = nil) {
        self.url = url
        self.kind = kind
        self.entries = entries
        self.sourceTarURL = sourceTarURL
    }

    public var files: [ArchiveEntry] { entries.filter { !$0.isDirectory } }
    public var directories: [ArchiveEntry] { entries.filter { $0.isDirectory } }
    public var totalSize: UInt64 { files.reduce(0) { $0 &+ $1.size } }
    public var totalPackedSize: UInt64 { files.reduce(0) { $0 &+ ($1.packedSize ?? 0) } }
    public var containsEncryptedEntries: Bool { entries.contains(where: { $0.encrypted }) }
    public var hasUnsafeEntries: Bool { entries.contains(where: { $0.isUnsafe }) }

    public var canEdit: Bool {
        let ext = url.pathExtension.lowercased()
        guard (kind == .zip && ext == "zip") || (kind == .sevenZip && ext == "7z") else { return false }
        return !entries.contains { ArchiveNameCodec.containsEscapedBytes($0.rawPath) }
    }

    public func entries(in directory: String) -> [ArchiveEntry] {
        entries.filter { $0.parentPath == directory }
    }

    public func matches(query: String) -> [ArchiveEntry] {
        let folded = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        guard !folded.isEmpty else { return [] }
        return entries.filter { $0.searchText.contains(folded) }
    }
}

public enum CompressionLevel: String, CaseIterable, Identifiable, Sendable {
    case store
    case fast
    case balanced
    case maximum

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .store: return "仅打包"
        case .fast: return "更快"
        case .balanced: return "均衡"
        case .maximum: return "更小"
        }
    }

    public var detail: String {
        switch self {
        case .store: return "几乎不压缩，速度最快"
        case .fast: return "适合大量图片和视频"
        case .balanced: return "日常文件的推荐选择"
        case .maximum: return "文件更小，耗时更长"
        }
    }

    public var level: Int {
        switch self {
        case .store: return 0
        case .fast: return 1
        case .balanced: return 5
        case .maximum: return 9
        }
    }
}

public enum CreatedArchiveFormat: String, CaseIterable, Identifiable, Sendable {
    case zip
    case sevenZip
    case tar
    case tarGzip

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7Z"
        case .tar: return "TAR"
        case .tarGzip: return "TAR.GZ"
        }
    }

    public var detail: String {
        switch self {
        case .zip: return "兼容性最好"
        case .sevenZip: return "压缩率更高"
        case .tar: return "不压缩，归档更快"
        case .tarGzip: return "适合 Mac 与 Linux"
        }
    }

    public var filenameExtension: String {
        switch self {
        case .zip: return "zip"
        case .sevenZip: return "7z"
        case .tar: return "tar"
        case .tarGzip: return "tar.gz"
        }
    }

    public var supportsEncryption: Bool { self == .zip || self == .sevenZip }
    public var supportsVolumes: Bool { self == .zip || self == .sevenZip }
}

public struct VolumeChoice: Identifiable, Hashable, Sendable {
    public let megabytes: Int
    public let title: String
    public var id: Int { megabytes }

    public static let common: [VolumeChoice] = [
        .init(megabytes: 100, title: "100 MB"),
        .init(megabytes: 512, title: "512 MB"),
        .init(megabytes: 1024, title: "1 GB"),
        .init(megabytes: 2048, title: "2 GB")
    ]
}

public struct ExtractionResult: Sendable {
    public let destination: URL
    public let extractedURLs: [URL]
}

public struct FilePreviewArtifact: Sendable {
    public let fileURL: URL
    public let directory: URL
}

public final class ArchiveProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancellationRequested = false

    public init() {}

    public func install(_ process: Process) {
        lock.lock()
        self.process = process
        let shouldCancel = cancellationRequested
        lock.unlock()
        if shouldCancel { process.terminate() }
    }

    public func cancel() {
        lock.lock()
        cancellationRequested = true
        let process = self.process
        lock.unlock()
        process?.terminate()
    }

    public var isCancellationRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancellationRequested
    }
}

public enum ArchiveError: LocalizedError, Sendable {
    case missingEngine
    case passwordRequired
    case wrongPassword
    case cancelled
    case unsafeEntries
    case unsupported(String)
    case previewTooLarge(String)
    case destinationInsideSource(String)
    case invalidDestination(String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingEngine:
            return "找不到内置的解压引擎。请重新安装应用。"
        case .passwordRequired:
            return "这个压缩包需要密码。"
        case .wrongPassword:
            return "密码不正确，请再试一次。"
        case .cancelled:
            return "操作已取消。"
        case .unsafeEntries:
            return "压缩包里包含指向外部位置的路径，已停止处理以保护你的文件。"
        case .unsupported(let message):
            return message
        case .previewTooLarge(let message):
            return message
        case .destinationInsideSource(let name):
            return "保存位置在所选文件夹“\(name)”里面。请换一个位置，避免把压缩包自己装进去。"
        case .invalidDestination(let message):
            return message
        case .commandFailed(let message):
            return message
        }
    }

    public var failureReason: String? {
        if case .commandFailed(let message) = self { return message }
        return nil
    }
}
