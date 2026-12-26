import AppKit
import ArchiveCore
import Foundation

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    @MainActor
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Key {
        static let prefix = "Openzip.Prefs."
        static let appearance = prefix + "appearance"
        static let quitOnLastWindowClose = prefix + "quitOnLastWindowClose"
        static let showThumbnails = prefix + "showThumbnails"
        static let defaultViewMode = prefix + "defaultViewMode"
        static let defaultSortField = prefix + "defaultSortField"
        static let defaultSortAscending = prefix + "defaultSortAscending"
        static let showInspectorOnOpen = prefix + "showInspectorOnOpen"
        static let defaultCreateFormat = prefix + "defaultCreateFormat"
        static let defaultCompressionLevel = prefix + "defaultCompressionLevel"
        static let defaultVolumeMegabytes = prefix + "defaultVolumeMegabytes"
        static let autoOpenCreatedArchive = prefix + "autoOpenCreatedArchive"
    }

    @Published var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            guard oldValue != appearance else { return }
            appearance.apply()
        }
    }
    @Published var quitOnLastWindowClose: Bool {
        didSet { defaults.set(quitOnLastWindowClose, forKey: Key.quitOnLastWindowClose) }
    }
    @Published var showThumbnails: Bool {
        didSet { defaults.set(showThumbnails, forKey: Key.showThumbnails) }
    }
    @Published var defaultViewMode: BrowserViewMode {
        didSet { defaults.set(defaultViewMode.rawValue, forKey: Key.defaultViewMode) }
    }
    @Published var defaultSortField: SortField {
        didSet { defaults.set(defaultSortField.rawValue, forKey: Key.defaultSortField) }
    }
    @Published var defaultSortAscending: Bool {
        didSet { defaults.set(defaultSortAscending, forKey: Key.defaultSortAscending) }
    }
    @Published var showInspectorOnOpen: Bool {
        didSet { defaults.set(showInspectorOnOpen, forKey: Key.showInspectorOnOpen) }
    }
    @Published var defaultCreateFormat: CreatedArchiveFormat {
        didSet {
            defaults.set(defaultCreateFormat.rawValue, forKey: Key.defaultCreateFormat)
            if !defaultCreateFormat.supportsVolumes && defaultVolumeMegabytes != 0 {
                defaultVolumeMegabytes = 0
            }
        }
    }
    @Published var defaultCompressionLevel: CompressionLevel {
        didSet { defaults.set(defaultCompressionLevel.rawValue, forKey: Key.defaultCompressionLevel) }
    }
    @Published var defaultVolumeMegabytes: Int {
        didSet { defaults.set(defaultVolumeMegabytes, forKey: Key.defaultVolumeMegabytes) }
    }
    @Published var autoOpenCreatedArchive: Bool {
        didSet { defaults.set(autoOpenCreatedArchive, forKey: Key.autoOpenCreatedArchive) }
    }

    private let defaults: UserDefaults

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppAppearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        quitOnLastWindowClose = Self.boolean(defaults, Key.quitOnLastWindowClose, fallback: true)
        showThumbnails = Self.boolean(defaults, Key.showThumbnails, fallback: true)
        defaultViewMode = BrowserViewMode(rawValue: defaults.string(forKey: Key.defaultViewMode) ?? "") ?? .list
        defaultSortField = SortField(rawValue: defaults.string(forKey: Key.defaultSortField) ?? "") ?? .name
        defaultSortAscending = Self.boolean(defaults, Key.defaultSortAscending, fallback: true)
        showInspectorOnOpen = Self.boolean(defaults, Key.showInspectorOnOpen, fallback: true)
        let savedFormat = CreatedArchiveFormat(rawValue: defaults.string(forKey: Key.defaultCreateFormat) ?? "") ?? .zip
        defaultCreateFormat = savedFormat
        defaultCompressionLevel = CompressionLevel(rawValue: defaults.string(forKey: Key.defaultCompressionLevel) ?? "") ?? .balanced
        let savedVolume = Self.integer(defaults, Key.defaultVolumeMegabytes, fallback: 0)
        defaultVolumeMegabytes = savedFormat.supportsVolumes && VolumeChoice.common.contains(where: { $0.megabytes == savedVolume }) ? savedVolume : 0
        autoOpenCreatedArchive = Self.boolean(defaults, Key.autoOpenCreatedArchive, fallback: true)
    }

    private static func boolean(_ defaults: UserDefaults, _ key: String, fallback: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? fallback
    }

    private static func integer(_ defaults: UserDefaults, _ key: String, fallback: Int) -> Int {
        defaults.object(forKey: key) as? Int ?? fallback
    }
}

enum PreviewCache {
    static var directory: URL {
        let fileManager = FileManager.default
        let caches = (try? fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: false))
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
        return caches.appendingPathComponent("local.david.openzip/Previews", isDirectory: true)
    }

    static func sizeInBytes() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey],
            options: []
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func clear() throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return }
        for child in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: []) {
            try fileManager.removeItem(at: child)
        }
    }

    static func label(for bytes: Int64?) -> String {
        guard let bytes else { return "正在计算…" }
        guard bytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
