import AppKit
import ArchiveCore
import CoreText
import Foundation
import SwiftUI

enum BrowserViewMode: String, CaseIterable, Identifiable {
    case list
    case icons
    case columns

    var id: String { rawValue }
}

enum SortField: String, CaseIterable, Identifiable {
    case name
    case size
    case modified

    var id: String { rawValue }
}

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct PasswordPrompt: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let action: (String) -> Void
}

struct OperationState: Identifiable {
    let id = UUID()
    let title: String
    var detail: String
}

struct Notice: Identifiable {
    let id = UUID()
    let message: String
    let revealURL: URL?
}

struct RecentArchive: Identifiable, Hashable {
    let path: String
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    var kind: ArchiveKind { ArchiveKind.detect(from: url) }
}

struct NewArchiveConfiguration {
    let sources: [URL]
    let destination: URL
    let format: CreatedArchiveFormat
    let level: CompressionLevel
    let password: String?
    let volumeMegabytes: Int?
    var excludeMacMetadata = false
}

struct HoverPreviewState: Identifiable {
    var id: String { entry.id }
    let entry: ArchiveEntry
    let anchor: CGRect
    let payload: PreviewPayload
    let fileURL: URL
}

struct ArchiveAncestorFrame {
    let title: String
    let listing: ArchiveListing
    let currentDirectory: String
    let backStack: [String]
    let forwardStack: [String]
    let selection: Set<ArchiveEntry.ID>
    let password: String?
    let temporaryDirectory: URL?
}

struct ArchiveBreadcrumbStep: Identifiable {
    enum Kind {
        case archive
        case directory
    }

    let id: String
    let kind: Kind
    let title: String
    let depth: Int
    let directory: String
    let isCurrent: Bool
}

@MainActor
final class ArchiveStore: ObservableObject {
    static let shared = ArchiveStore()

    @Published var listing: ArchiveListing?
    @Published var currentDirectory: String = ""
    @Published var selection = Set<ArchiveEntry.ID>()
    @Published var backStack: [String] = []
    @Published var forwardStack: [String] = []
    @Published var viewMode: BrowserViewMode = .list
    @Published var sortField: SortField = .name
    @Published var sortAscending = true
    @Published var searchText = ""
    @Published var inspectorVisible = true
    @Published var isLoadingArchive = false
    @Published var operation: OperationState?
    @Published var alert: AppAlert?
    @Published var notice: Notice?
    @Published var passwordPrompt: PasswordPrompt?
    @Published var previewPayload: PreviewPayload?
    @Published var previewFileURL: URL?
    @Published var previewEntryID: String?
    @Published var isPreviewLoading = false
    @Published var isQuickPreviewPresented = false
    @Published var showCreateSheet = false
    @Published var recentArchives: [RecentArchive]
    @Published private(set) var thumbnails: [String: NSImage] = [:]
    @Published private(set) var thumbnailGeneration = UUID()
    @Published private(set) var archiveTrail: [ArchiveAncestorFrame] = []
    @Published private(set) var currentArchiveTitle: String?
    @Published private(set) var hoverPreview: HoverPreviewState?

    private var archivePassword: String?
    private var thumbnailTasks: [String: Task<ThumbnailImageBox?, Never>] = [:]
    private var thumbnailHandles: [String: ArchiveProcessHandle] = [:]
    private var thumbnailFailures = Set<String>()
    private var thumbnailOrder: [String] = []
    private let thumbnailLimit = 180
    private var activeHandle: ArchiveProcessHandle?
    private var activeTemporaryDirectory: URL?
    private var pendingNested: (entry: ArchiveEntry, artifact: FilePreviewArtifact)?
    private var hoverCandidateID: String?
    private var hoverTask: Task<Void, Never>?
    private var hoverHandle: ArchiveProcessHandle?
    private var previewHandle: ArchiveProcessHandle?
    private var previewTask: Task<Void, Never>?
    private var openingURL: URL?
    private var entryIndex: [String: ArchiveEntry] = [:]
    private var noticeTask: Task<Void, Never>?
    private let recentKey = "Openzip.RecentArchives"

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        recentArchives = saved
            .filter { FileManager.default.fileExists(atPath: $0) }
            .prefix(8)
            .map(RecentArchive.init(path:))
        applyWindowDefaults()
    }

    func applyWindowDefaults() {
        let settings = AppSettings.shared
        viewMode = settings.defaultViewMode
        sortField = settings.defaultSortField
        sortAscending = settings.defaultSortAscending
        inspectorVisible = settings.showInspectorOnOpen
    }

    // MARK: - Derived browser state

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayedEntries: [ArchiveEntry] {
        guard let listing else { return [] }
        let base = isSearching ? listing.matches(query: searchText) : listing.entries(in: currentDirectory)
        return base.sorted(by: entrySort)
    }

    var selectedEntries: [ArchiveEntry] {
        selection.compactMap { entryIndex[$0] }
    }

    var currentDirectoryName: String {
        if currentDirectory.isEmpty { return listing?.url.lastPathComponent ?? "压缩包" }
        return (currentDirectory as NSString).lastPathComponent
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { !currentDirectory.isEmpty || !archiveTrail.isEmpty }

    var breadcrumbComponents: [(name: String, path: String)] {
        var result: [(String, String)] = []
        var built = ""
        for component in currentDirectory.split(separator: "/") {
            built = built.isEmpty ? String(component) : built + "/" + component
            result.append((String(component), built))
        }
        return result
    }

    var selectedSize: UInt64 {
        selectedEntries.reduce(0) { $0 &+ $1.size }
    }

    var isBusy: Bool { isLoadingArchive || operation != nil }

    var rootArchiveName: String {
        archiveTrail.first?.title ?? currentArchiveTitle ?? listing?.url.lastPathComponent ?? "Openzip"
    }

    /// The archive on disk the user originally opened. Nested frames point at
    /// private staging copies and must never leak those paths to Finder/defaults.
    var rootArchiveURL: URL? {
        archiveTrail.first?.listing.url ?? listing?.url
    }

    var canEditCurrentArchive: Bool {
        archiveTrail.isEmpty && listing?.canEdit == true
    }

    var archiveBreadcrumbSteps: [ArchiveBreadcrumbStep] {
        guard listing != nil else { return [] }
        var steps: [ArchiveBreadcrumbStep] = []
        for (depth, frame) in archiveTrail.enumerated() {
            steps.append(ArchiveBreadcrumbStep(id: "archive-\(depth)", kind: .archive, title: frame.title, depth: depth, directory: "", isCurrent: false))
            var built = ""
            for component in frame.currentDirectory.split(separator: "/") {
                built = built.isEmpty ? String(component) : built + "/" + component
                steps.append(ArchiveBreadcrumbStep(id: "folder-\(depth)-\(built)", kind: .directory, title: String(component), depth: depth, directory: built, isCurrent: false))
            }
        }
        let activeDepth = archiveTrail.count
        let activeTitle = currentArchiveTitle ?? listing?.url.lastPathComponent ?? "压缩包"
        steps.append(ArchiveBreadcrumbStep(id: "archive-\(activeDepth)", kind: .archive, title: activeTitle, depth: activeDepth, directory: "", isCurrent: currentDirectory.isEmpty && !isSearching))
        var built = ""
        for component in currentDirectory.split(separator: "/") {
            built = built.isEmpty ? String(component) : built + "/" + component
            steps.append(ArchiveBreadcrumbStep(id: "folder-\(activeDepth)-\(built)", kind: .directory, title: String(component), depth: activeDepth, directory: built, isCurrent: built == currentDirectory && !isSearching))
        }
        return steps
    }

    private func entrySort(_ lhs: ArchiveEntry, _ rhs: ArchiveEntry) -> Bool {
        if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
        let ordered: ComparisonResult
        switch sortField {
        case .name:
            ordered = lhs.name.localizedStandardCompare(rhs.name)
        case .size:
            ordered = lhs.size == rhs.size ? lhs.name.localizedStandardCompare(rhs.name) : (lhs.size < rhs.size ? .orderedAscending : .orderedDescending)
        case .modified:
            let left = lhs.modified ?? .distantPast
            let right = rhs.modified ?? .distantPast
            ordered = left == right ? lhs.name.localizedStandardCompare(rhs.name) : (left < right ? .orderedAscending : .orderedDescending)
        }
        return sortAscending ? ordered == .orderedAscending : ordered == .orderedDescending
    }

    // MARK: - Opening

    func chooseArchive() {
        guard !isBusy else {
            alert = AppAlert(title: "先完成当前任务", message: "读取、压缩或解压完成后，就可以打开另一个压缩包。")
            return
        }
        let panel = NSOpenPanel()
        panel.title = "打开压缩包"
        panel.message = "选择 ZIP、7Z、RAR、TAR、GZ 等归档文件"
        panel.prompt = "打开"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            open(url)
        }
    }

    func open(_ url: URL, password: String? = nil) {
        guard operation == nil else {
            alert = AppAlert(title: "先完成当前任务", message: "还有压缩或解压任务正在进行，完成后再打开另一个压缩包。")
            return
        }
        let url = url.standardizedFileURL
        if isLoadingArchive && openingURL == url { return }
        passwordPrompt = nil
        discardPendingNested()
        dismissHoverPreview()
        activeHandle?.cancel()
        openingURL = url
        isLoadingArchive = true
        previewHandle?.cancel()
        previewPayload = nil
        dismissQuickPreview()

        let handle = ArchiveProcessHandle()
        activeHandle = handle
        Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.listArchive(at: url, password: password, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.isLoadingArchive = false
                self.openingURL = nil
                self.apply(listed, password: password, resetNavigation: true)
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.isLoadingArchive = false
                self.openingURL = nil
                self.handleFailure(error, archiveURL: url)
            }
        }
    }

    private func apply(_ listed: ArchiveListing, password: String?, resetNavigation: Bool) {
        QuickLookPageLoader.shared.removeAll()
        cleanupArchiveTemps()
        discardPendingNested()
        archiveTrail = []
        activeTemporaryDirectory = nil
        listing = listed
        currentArchiveTitle = listed.url.lastPathComponent
        archivePassword = password
        entryIndex = Dictionary(uniqueKeysWithValues: listed.entries.map { ($0.path, $0) })
        selection.removeAll()
        searchText = ""
        if resetNavigation {
            currentDirectory = ""
            backStack = []
            forwardStack = []
        } else if !currentDirectory.isEmpty {
            var candidate = currentDirectory
            while !candidate.isEmpty && entryIndex[candidate]?.isDirectory != true {
                candidate = (candidate as NSString).deletingLastPathComponent
            }
            currentDirectory = candidate
        }
        resetPreview()
        resetThumbnails()
        addRecent(listed.url)
        NSApp.mainWindow?.title = listed.url.lastPathComponent
#if DEBUG
        runHoverVisualProbeIfRequested()
#endif
    }

#if DEBUG
    private func runHoverVisualProbeIfRequested() {
        guard let target = ProcessInfo.processInfo.environment["OPENZIP_HOVER_PROBE"], !target.isEmpty else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, !Task.isCancelled, let listing = self.listing else { return }
            guard let entry = listing.entries.first(where: { !$0.isDirectory && ($0.name == target || $0.name.contains(target)) }) else { return }
            self.beginHoverPreview(entry, anchor: .zero)
        }
    }
#endif

    private func handleFailure(_ error: Error, archiveURL: URL) {
        if let archiveError = error as? ArchiveError {
            switch archiveError {
            case .cancelled:
                return
            case .passwordRequired, .wrongPassword:
                let wrong = { if case .wrongPassword = archiveError { return true }; return false }()
                passwordPrompt = PasswordPrompt(
                    title: wrong ? "密码不正确" : "这个压缩包需要密码",
                    message: "请输入“\(archiveURL.lastPathComponent)”的密码。密码只在本次打开期间保存在内存中。"
                ) { [weak self] password in
                    self?.open(archiveURL, password: password)
                }
                return
            default:
                break
            }
        }
        alert = AppAlert(title: "无法打开压缩包", message: error.localizedDescription)
    }

    func returnToHome() {
        guard operation == nil, !isLoadingArchive else {
            alert = AppAlert(title: "先完成当前任务", message: "压缩包仍在读取或当前操作尚未结束，完成后再返回首页。")
            return
        }
        dismissNotice()
        closeArchive()
    }

    func closeArchive() {
        guard operation == nil else {
            alert = AppAlert(title: "先完成当前任务", message: "关闭压缩包前，请先等待任务完成或取消任务。")
            return
        }
        activeHandle?.cancel()
        previewHandle?.cancel()
        dismissHoverPreview()
        cleanupArchiveTemps()
        discardPendingNested()
        archiveTrail = []
        activeTemporaryDirectory = nil
        currentArchiveTitle = nil
        listing = nil
        entryIndex = [:]
        currentDirectory = ""
        selection.removeAll()
        searchText = ""
        archivePassword = nil
        backStack = []
        forwardStack = []
        QuickLookPageLoader.shared.removeAll()
        resetPreview()
        resetThumbnails()
        NSApp.mainWindow?.title = "Openzip"
    }

    private func addRecent(_ url: URL) {
        let new = RecentArchive(path: url.standardizedFileURL.path)
        recentArchives.removeAll { $0.path == new.path }
        recentArchives.insert(new, at: 0)
        recentArchives = Array(recentArchives.prefix(8))
        UserDefaults.standard.set(recentArchives.map(\.path), forKey: recentKey)
    }

    func removeRecent(_ recent: RecentArchive) {
        recentArchives.removeAll { $0.path == recent.path }
        UserDefaults.standard.set(recentArchives.map(\.path), forKey: recentKey)
    }

    func clearRecentArchives() {
        recentArchives.removeAll()
        UserDefaults.standard.removeObject(forKey: recentKey)
    }

    func clearPreviewCache() async {
        let previewJob = previewTask
        let hoverJob = hoverTask
        let thumbnailJobs = Array(thumbnailTasks.values)
        dismissHoverPreview()
        QuickLookPageLoader.shared.removeAll()
        resetPreview()
        // Renderers delete their extraction folders as they finish. Let them
        // clean up before removing the cache so nothing is recreated afterward.
        for job in thumbnailJobs {
            _ = await job.value
        }
        if let previewJob {
            await previewJob.value
        }
        if let hoverJob {
            await hoverJob.value
        }
        try? PreviewCache.clear()
    }

    // MARK: - Navigation and selection

    func entries(in directory: String) -> [ArchiveEntry] {
        guard let listing else { return [] }
        return listing.entries(in: directory).sorted(by: entrySort)
    }

    /// Finder-style column browsing: a folder reveals the next column while a
    /// file keeps the column chain and becomes the active preview target.
    func clickColumnEntry(_ entry: ArchiveEntry, extendingSelection: Bool = false) {
        dismissHoverPreview()
        NSApp.keyWindow?.makeFirstResponder(nil)
        searchText = ""
        if entry.isDirectory && !FlowActionPlanner.isApplication(entry) {
            selection = []
            changeDirectory(to: entry.path, pushHistory: true)
            return
        }
        if currentDirectory != entry.parentPath {
            changeDirectory(to: entry.parentPath, pushHistory: true)
        }
        if extendingSelection {
            if selection.contains(entry.id) { selection.remove(entry.id) } else { selection.insert(entry.id) }
        } else {
            selection = [entry.id]
        }
        refreshPreview()
    }

    func clickEntry(_ entry: ArchiveEntry, extendingSelection: Bool = false) {
        dismissHoverPreview()
        NSApp.keyWindow?.makeFirstResponder(nil)
        if extendingSelection {
            if selection.contains(entry.id) {
                selection.remove(entry.id)
            } else {
                selection.insert(entry.id)
            }
        } else {
            selection = [entry.id]
        }
        refreshPreview()
    }

    func enter(_ entry: ArchiveEntry) {
        guard entry.isDirectory else { return }
        if isSearching { searchText = "" }
        changeDirectory(to: entry.path, pushHistory: true)
    }

    func reveal(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            searchText = ""
            changeDirectory(to: entry.path, pushHistory: true)
        } else {
            searchText = ""
            if currentDirectory != entry.parentPath {
                changeDirectory(to: entry.parentPath, pushHistory: true)
            }
            selection = [entry.id]
            refreshPreview()
        }
    }

    func changeDirectory(to path: String, pushHistory: Bool) {
        guard path != currentDirectory else { return }
        dismissHoverPreview()
        if pushHistory {
            backStack.append(currentDirectory)
            forwardStack.removeAll()
        }
        currentDirectory = path
        selection.removeAll()
        resetPreview()
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        dismissHoverPreview()
        forwardStack.append(currentDirectory)
        currentDirectory = previous
        selection.removeAll()
        resetPreview()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        dismissHoverPreview()
        backStack.append(currentDirectory)
        currentDirectory = next
        selection.removeAll()
        resetPreview()
    }

    func goUp() {
        if !currentDirectory.isEmpty {
            let parent = (currentDirectory as NSString).deletingLastPathComponent
            changeDirectory(to: parent, pushHistory: true)
        } else if !archiveTrail.isEmpty {
            restoreAncestor(depth: archiveTrail.count - 1)
        }
    }

    func handleDoubleClick(_ entry: ArchiveEntry, inSearch: Bool = false) {
        dismissHoverPreview()
        if entry.isDirectory {
            if inSearch { searchText = "" }
            changeDirectory(to: entry.path, pushHistory: true)
        } else if isNestedArchive(entry) {
            openNestedArchive(entry)
        } else {
            selection = [entry.id]
            refreshPreview()
            isQuickPreviewPresented = true
        }
    }

    // MARK: - Nested archives

    func isNestedArchive(_ entry: ArchiveEntry) -> Bool {
        !entry.isDirectory && ArchiveKind.detect(from: URL(fileURLWithPath: entry.name)) != .other
    }

    func openSelectedNestedArchive() {
        guard selectedEntries.count == 1, let entry = selectedEntries.first, isNestedArchive(entry) else { return }
        openNestedArchive(entry)
    }

    func activateSelectedEntry() {
        guard selectedEntries.count == 1, let entry = selectedEntries.first else { return }
        handleDoubleClick(entry, inSearch: isSearching)
    }

    func openNestedArchive(_ entry: ArchiveEntry, extractionPassword: String? = nil) {
        guard operation == nil, !isLoadingArchive else {
            alert = AppAlert(title: "先完成当前任务", message: "当前操作完成后，就可以继续打开嵌套压缩包。")
            return
        }
        guard let parentListing = listing, isNestedArchive(entry) else { return }
        dismissHoverPreview()
        previewHandle?.cancel()
        dismissQuickPreview()
        isLoadingArchive = true
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        let extractionSecret = extractionPassword ?? archivePassword
        let listingPassword = extractionPassword ?? (entry.encrypted ? archivePassword : nil)

        Task { [weak self] in
            do {
                let artifact = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.prepareNestedArchive(for: entry, in: parentListing, password: extractionSecret, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else {
                    try? FileManager.default.removeItem(at: artifact.directory)
                    return
                }
                do {
                    let listed = try await Task.detached(priority: .userInitiated) {
                        try ArchiveService.listArchive(at: artifact.fileURL, password: listingPassword, handle: handle)
                    }.value
                    guard self.activeHandle === handle else {
                        try? FileManager.default.removeItem(at: artifact.directory)
                        return
                    }
                    self.activeHandle = nil
                    self.isLoadingArchive = false
                    self.pendingNested = nil
                    self.applyNested(listed, entry: entry, title: entry.name, artifact: artifact, password: listingPassword)
                } catch {
                    guard self.activeHandle === handle else {
                        try? FileManager.default.removeItem(at: artifact.directory)
                        return
                    }
                    self.activeHandle = nil
                    self.isLoadingArchive = false
                    if let archiveError = error as? ArchiveError, case .cancelled = archiveError {
                        try? FileManager.default.removeItem(at: artifact.directory)
                        return
                    }
                    if self.isPasswordError(error) {
                        self.pendingNested = (entry, artifact)
                        self.requestPassword(title: "这个嵌套压缩包需要密码", message: "输入“\(entry.name)”的密码。它只在本次浏览期间保存在内存中。") { [weak self] password in
                            self?.continueOpeningNested(password: password)
                        }
                    } else {
                        try? FileManager.default.removeItem(at: artifact.directory)
                        self.alert = AppAlert(title: "无法打开嵌套压缩包", message: error.localizedDescription)
                    }
                }
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.isLoadingArchive = false
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError { return }
                if self.isPasswordError(error) {
                    let wrong = { if case .wrongPassword? = error as? ArchiveError { return true }; return false }()
                    self.requestPassword(title: wrong ? "密码不正确" : "输入密码以打开嵌套压缩包", message: "“\(entry.name)”本身已加密。输入它的密码后继续打开；密码只在本次浏览期间保存在内存中。") { [weak self] next in
                        self?.openNestedArchive(entry, extractionPassword: next)
                    }
                    return
                }
                self.alert = AppAlert(title: "无法打开嵌套压缩包", message: error.localizedDescription)
            }
        }
    }

    private func continueOpeningNested(password: String) {
        guard let pending = pendingNested, operation == nil else { return }
        isLoadingArchive = true
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.listArchive(at: pending.artifact.fileURL, password: password, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.isLoadingArchive = false
                self.pendingNested = nil
                self.applyNested(listed, entry: pending.entry, title: pending.entry.name, artifact: pending.artifact, password: password)
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.isLoadingArchive = false
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError {
                    self.pendingNested = nil
                    try? FileManager.default.removeItem(at: pending.artifact.directory)
                    return
                }
                if self.isPasswordError(error) {
                    let wrong = { if case .wrongPassword? = error as? ArchiveError { return true }; return false }()
                    self.requestPassword(title: wrong ? "密码不正确" : "这个嵌套压缩包需要密码", message: "输入“\(pending.entry.name)”的密码后继续打开。") { [weak self] next in
                        self?.continueOpeningNested(password: next)
                    }
                } else {
                    self.pendingNested = nil
                    try? FileManager.default.removeItem(at: pending.artifact.directory)
                    self.alert = AppAlert(title: "无法打开嵌套压缩包", message: error.localizedDescription)
                }
            }
        }
    }

    private func applyNested(_ listed: ArchiveListing, entry: ArchiveEntry, title: String, artifact: FilePreviewArtifact, password: String?) {
        guard let current = listing else {
            try? FileManager.default.removeItem(at: artifact.directory)
            return
        }
        archiveTrail.append(ArchiveAncestorFrame(
            title: currentArchiveTitle ?? current.url.lastPathComponent,
            listing: current,
            currentDirectory: entry.parentPath,
            backStack: backStack,
            forwardStack: forwardStack,
            selection: [entry.id],
            password: archivePassword,
            temporaryDirectory: activeTemporaryDirectory
        ))
        listing = listed
        currentArchiveTitle = title
        activeTemporaryDirectory = artifact.directory
        archivePassword = password
        entryIndex = Dictionary(uniqueKeysWithValues: listed.entries.map { ($0.path, $0) })
        currentDirectory = ""
        backStack = []
        forwardStack = []
        selection.removeAll()
        searchText = ""
        resetPreview()
        resetThumbnails()
        NSApp.mainWindow?.title = rootArchiveName
    }

    func restoreAncestor(depth: Int, directory: String? = nil) {
        guard depth >= 0, depth < archiveTrail.count else { return }
        previewHandle?.cancel()
        dismissQuickPreview()
        var target: ArchiveAncestorFrame?
        while archiveTrail.count > depth {
            if let currentTemp = activeTemporaryDirectory {
                try? FileManager.default.removeItem(at: currentTemp)
            }
            activeTemporaryDirectory = nil
            let frame = archiveTrail.removeLast()
            target = frame
            activeTemporaryDirectory = frame.temporaryDirectory
        }
        guard let target else { return }
        listing = target.listing
        currentArchiveTitle = target.title
        archivePassword = target.password
        entryIndex = Dictionary(uniqueKeysWithValues: target.listing.entries.map { ($0.path, $0) })
        currentDirectory = directory ?? target.currentDirectory
        backStack = target.backStack
        forwardStack = target.forwardStack
        selection = target.selection
        searchText = ""
        resetPreview()
        resetThumbnails()
        NSApp.mainWindow?.title = rootArchiveName
    }

    func selectBreadcrumb(_ step: ArchiveBreadcrumbStep) {
        if step.depth < archiveTrail.count {
            restoreAncestor(depth: step.depth, directory: step.directory)
            return
        }
        searchText = ""
        if step.kind == .archive {
            if !currentDirectory.isEmpty { changeDirectory(to: "", pushHistory: true) }
        } else if currentDirectory != step.directory {
            changeDirectory(to: step.directory, pushHistory: true)
        }
    }

    private func isPasswordError(_ error: Error) -> Bool {
        guard let archiveError = error as? ArchiveError else { return false }
        switch archiveError {
        case .passwordRequired, .wrongPassword: return true
        default: return false
        }
    }

    private func cleanupArchiveTemps() {
        if let activeTemporaryDirectory {
            try? FileManager.default.removeItem(at: activeTemporaryDirectory)
        }
        for frame in archiveTrail {
            if let directory = frame.temporaryDirectory {
                try? FileManager.default.removeItem(at: directory)
            }
        }
    }

    func toggleSort(_ field: SortField) {
        if sortField == field {
            sortAscending.toggle()
        } else {
            sortField = field
            sortAscending = true
        }
    }

    // MARK: - Hover preview

    func beginHoverPreview(_ entry: ArchiveEntry, anchor: CGRect) {
        guard let listing,
              !isQuickPreviewPresented,
              operation == nil,
              !isLoadingArchive,
              !entry.isDirectory,
              !entry.isUnsafe else { return }
        if hoverCandidateID == entry.id { return }
        cancelHoverPreviewWork()
        hoverCandidateID = entry.id
        let password = archivePassword
        hoverTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(360))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.hoverCandidateID == entry.id else { return }
            if self.previewEntryID == entry.id, let payload = self.previewPayload, payload.supportsHoverPreview, let url = self.previewFileURL {
                self.hoverPreview = HoverPreviewState(entry: entry, anchor: anchor, payload: payload, fileURL: url)
                return
            }
            if entry.encrypted && password == nil { return }
            let handle = ArchiveProcessHandle()
            self.hoverHandle = handle
            do {
                let result = try await Task.detached(priority: .utility) { () -> (FilePreviewArtifact, PreviewPayload) in
                    let artifact = try ArchiveService.preparePreview(for: entry, in: listing, password: password, handle: handle)
                    let payload = PreviewInspector.inspect(fileURL: artifact.fileURL, name: entry.name)
                    return (artifact, payload)
                }.value
                guard self.hoverCandidateID == entry.id, self.hoverHandle === handle, !Task.isCancelled else { return }
                self.hoverHandle = nil
                self.hoverTask = nil
                guard result.1.supportsHoverPreview else { return }
                self.hoverPreview = HoverPreviewState(entry: entry, anchor: anchor, payload: result.1, fileURL: result.0.fileURL)
            } catch {
                guard self.hoverHandle === handle else { return }
                self.hoverHandle = nil
                self.hoverTask = nil
            }
        }
    }

    func endHoverPreview(_ entry: ArchiveEntry? = nil) {
        if let entry, entry.id != hoverCandidateID, entry.id != hoverPreview?.entry.id { return }
        hoverCandidateID = nil
        cancelHoverPreviewWork()
    }

    func dismissHoverPreview() {
        hoverCandidateID = nil
        cancelHoverPreviewWork()
    }

    private func cancelHoverPreviewWork() {
        hoverTask?.cancel()
        hoverTask = nil
        hoverHandle?.cancel()
        hoverHandle = nil
        hoverPreview = nil
    }

    // MARK: - Thumbnails

    func thumbnail(for entry: ArchiveEntry) -> NSImage? {
        guard AppSettings.shared.showThumbnails else { return nil }
        return thumbnails[entry.id]
    }

    func requestThumbnail(for entry: ArchiveEntry) {
        guard AppSettings.shared.showThumbnails,
              let listing,
              thumbnails[entry.id] == nil,
              !thumbnailFailures.contains(entry.id),
              thumbnailTasks[entry.id] == nil,
              ArchiveThumbnailPolicy.supports(entry) else { return }
        if entry.encrypted && archivePassword == nil { return }

        let key = entry.id
        let generation = thumbnailGeneration
        let password = archivePassword
        let handle = ArchiveProcessHandle()
        let task = Task.detached(priority: .utility) {
            await ArchiveThumbnailRenderer.shared.render(entry: entry, in: listing, password: password, handle: handle)
        }
        thumbnailTasks[key] = task
        thumbnailHandles[key] = handle
        Task { [weak self] in
            let result = await task.value
            guard let self, self.thumbnailGeneration == generation else { return }
            self.thumbnailTasks[key] = nil
            self.thumbnailHandles[key] = nil
            if let image = result?.image {
                self.storeThumbnail(image, for: key)
            } else if !task.isCancelled {
                self.thumbnailFailures.insert(key)
            }
        }
    }

    private func refreshThumbnailsAfterUnlock() {
        thumbnailTasks.values.forEach { $0.cancel() }
        thumbnailHandles.values.forEach { $0.cancel() }
        thumbnailTasks.removeAll()
        thumbnailHandles.removeAll()
        thumbnailFailures.removeAll()
        thumbnailGeneration = UUID()
    }

    private func storeThumbnail(_ image: NSImage, for key: String) {
        thumbnails[key] = image
        thumbnailOrder.removeAll { $0 == key }
        thumbnailOrder.append(key)
        while thumbnailOrder.count > thumbnailLimit {
            let evicted = thumbnailOrder.removeFirst()
            thumbnails.removeValue(forKey: evicted)
        }
    }

    private func resetThumbnails() {
        thumbnailTasks.values.forEach { $0.cancel() }
        thumbnailHandles.values.forEach { $0.cancel() }
        thumbnailTasks.removeAll()
        thumbnailHandles.removeAll()
        thumbnailFailures.removeAll()
        thumbnailOrder.removeAll()
        thumbnails.removeAll()
        thumbnailGeneration = UUID()
    }

    // MARK: - Preview

    func refreshPreview() {
        dismissHoverPreview()
        previewHandle?.cancel()
        if isQuickPreviewPresented {
            dismissQuickPreview()
        }
        let selected = selectedEntries
        guard selected.count == 1, let entry = selected.first else {
            resetPreview()
            return
        }
        guard !entry.isDirectory else {
            resetPreview()
            return
        }
        loadPreview(for: entry, password: archivePassword, openWhenReady: false)
    }

    private func resetPreview() {
        previewHandle?.cancel()
        previewTask?.cancel()
        previewTask = nil
        isQuickPreviewPresented = false
        previewEntryID = nil
        previewPayload = nil
        previewFileURL = nil
        isPreviewLoading = false
    }

    private func loadPreview(for entry: ArchiveEntry, password: String?, openWhenReady: Bool) {
        guard let listing else { return }
        previewHandle?.cancel()
        previewEntryID = entry.id
        previewPayload = nil
        previewFileURL = nil
        isPreviewLoading = true

        if entry.encrypted && password == nil {
            isPreviewLoading = false
            previewPayload = .unsupported("这个文件已加密。输入密码后即可预览。")
            return
        }

        let handle = ArchiveProcessHandle()
        previewHandle = handle
        previewTask = Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) { () -> (FilePreviewArtifact, PreviewPayload) in
                    let artifact = try ArchiveService.preparePreview(for: entry, in: listing, password: password, handle: handle)
                    let payload = PreviewInspector.inspect(fileURL: artifact.fileURL, name: entry.name)
                    return (artifact, payload)
                }.value
                guard let self, self.previewHandle === handle, self.previewEntryID == entry.id else { return }
                self.previewHandle = nil
                self.previewTask = nil
                self.isPreviewLoading = false
                self.previewFileURL = result.0.fileURL
                self.previewPayload = result.1
                if openWhenReady {
                    NSWorkspace.shared.open(result.0.fileURL)
                }
            } catch {
                guard let self, self.previewHandle === handle, self.previewEntryID == entry.id else { return }
                self.previewHandle = nil
                self.previewTask = nil
                self.isPreviewLoading = false
                self.dismissQuickPreview()
                if let archiveError = error as? ArchiveError {
                    switch archiveError {
                    case .cancelled:
                        return
                    case .passwordRequired, .wrongPassword:
                        self.archivePassword = nil
                        self.requestPasswordForPreview(entry: entry, wrong: { if case .wrongPassword = archiveError { return true }; return false }(), openWhenReady: openWhenReady)
                        return
                    case .unsafeEntries:
                        self.previewPayload = .unsupported("这个项目可能指向压缩包以外的位置，已阻止预览。")
                        return
                    default:
                        self.previewPayload = .unsupported(error.localizedDescription)
                        return
                    }
                }
                self.previewPayload = .unsupported(error.localizedDescription)
            }
        }
    }

    func unlockPreview() {
        guard let id = previewEntryID, let entry = entryIndex[id] else { return }
        requestPasswordForPreview(entry: entry, wrong: false, openWhenReady: false)
    }

    func previewNeedsPassword(for entry: ArchiveEntry) -> Bool {
        entry.encrypted && archivePassword == nil
    }

    private func requestPasswordForPreview(entry: ArchiveEntry, wrong: Bool, openWhenReady: Bool) {
        passwordPrompt = PasswordPrompt(
            title: wrong ? "密码不正确" : "输入密码以预览",
            message: "密码用于解锁“\(entry.name)”，只在本次打开期间保存在内存中。"
        ) { [weak self] password in
            guard let self else { return }
            self.archivePassword = password
            self.refreshThumbnailsAfterUnlock()
            self.isQuickPreviewPresented = true
            self.loadPreview(for: entry, password: password, openWhenReady: openWhenReady)
        }
    }

    func toggleQuickPreview() {
        dismissHoverPreview()
        guard let entry = selectedEntries.first, selectedEntries.count == 1, !entry.isDirectory else { return }
        if isQuickPreviewPresented {
            dismissQuickPreview()
            return
        }
        if entry.encrypted && archivePassword == nil {
            requestPasswordForPreview(entry: entry, wrong: false, openWhenReady: false)
            return
        }
        if previewEntryID == entry.id, let previewFileURL, FileManager.default.fileExists(atPath: previewFileURL.path) {
            isQuickPreviewPresented = true
            return
        }
        if previewEntryID != entry.id || (previewPayload == nil && !isPreviewLoading) || previewFileURL == nil {
            isQuickPreviewPresented = true
            loadPreview(for: entry, password: archivePassword, openWhenReady: false)
        } else if previewFileURL != nil {
            isQuickPreviewPresented = true
        }
    }

    func dismissQuickPreview() {
        isQuickPreviewPresented = false
    }

    func openSelectedExternally() {
        guard let entry = selectedEntries.first else { return }
        if let previewFileURL {
            NSWorkspace.shared.open(previewFileURL)
            return
        }
        if entry.encrypted && archivePassword == nil {
            requestPasswordForPreview(entry: entry, wrong: false, openWhenReady: true)
            return
        }
        loadPreview(for: entry, password: archivePassword, openWhenReady: true)
    }

    // MARK: - Flow actions

    func installSelectedFonts() {
        let fonts = selectedEntries.filter(FlowActionPlanner.isFont)
        guard !fonts.isEmpty, operation == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = fonts.count == 1 ? "安装字体“\(fonts[0].name)”？" : "安装所选的 \(fonts.count) 个字体？"
        alert.informativeText = "字体将安装到当前用户的字体库，可在“字体册”中管理。已有的同名文件不会被覆盖。"
        alert.addButton(withTitle: "安装字体")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if fonts.contains(where: { $0.encrypted }) && archivePassword == nil {
            requestPassword(title: "输入解压密码", message: "所选字体已加密。输入密码后继续安装。") { [weak self] password in
                self?.archivePassword = password
                self?.beginFontInstallation(fonts, password: password)
            }
        } else {
            beginFontInstallation(fonts, password: archivePassword)
        }
    }

    private func beginFontInstallation(_ entries: [ArchiveEntry], password: String?) {
        performFlowExtraction(entries, title: "正在准备安装字体", password: password) { [weak self] urls, stage in
            self?.finishFontInstallation(urls, stage: stage)
        }
    }

    private func finishFontInstallation(_ stagedURLs: [URL], stage: URL) {
        defer { try? FileManager.default.removeItem(at: stage) }
        let fileManager = FileManager.default
        let fontsDirectory = ApplicationKitPaths.userFonts
        do {
            try fileManager.createDirectory(at: fontsDirectory, withIntermediateDirectories: true)
        } catch {
            alert = AppAlert(title: "字体没有安装", message: "无法打开当前用户的字体文件夹：\(error.localizedDescription)")
            return
        }
        var installed = 0
        var existing = 0
        var failures: [String] = []
        for source in stagedURLs where FlowActionPlanner.fontExtensions.contains(source.pathExtension.lowercased()) {
            let destination = fontsDirectory.appendingPathComponent(source.lastPathComponent)
            if fileManager.fileExists(atPath: destination.path) {
                existing += 1
                continue
            }
            do {
                try fileManager.copyItem(at: source, to: destination)
                var registrationError: Unmanaged<CFError>?
                if CTFontManagerRegisterFontsForURL(destination as CFURL, .user, &registrationError) {
                    installed += 1
                } else {
                    let message = registrationError.map { ($0.takeRetainedValue() as Error).localizedDescription } ?? "系统没有接受这个字体文件。"
                    try? fileManager.removeItem(at: destination)
                    failures.append("\(source.lastPathComponent)：\(message)")
                }
            } catch {
                failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            alert = AppAlert(title: installed > 0 ? "部分字体没有安装" : "字体没有安装", message: failures.prefix(4).joined(separator: "\n"))
        }
        if installed > 0 {
            let suffix = existing > 0 ? "，另有 \(existing) 个已存在" : ""
            showNotice("已安装 \(installed) 个字体\(suffix)", revealURL: fontsDirectory)
        } else if failures.isEmpty && existing > 0 {
            showNotice("所选 \(existing) 个字体已经安装", revealURL: fontsDirectory)
        }
    }

    func installSelectedApps() {
        let applications = selectedEntries.filter(FlowActionPlanner.isApplication)
        guard !applications.isEmpty, operation == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = applications.count == 1 ? "安装应用“\(applications[0].name)”？" : "安装所选的 \(applications.count) 个应用？"
        alert.informativeText = "应用将复制到当前用户的“应用程序”文件夹，不会覆盖已有的同名应用，也不需要管理员权限。"
        alert.addButton(withTitle: "安装应用")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if applications.contains(where: { $0.encrypted }) && archivePassword == nil {
            requestPassword(title: "输入解压密码", message: "所选应用已加密。输入密码后继续安装。") { [weak self] password in
                self?.archivePassword = password
                self?.beginApplicationInstallation(applications, password: password)
            }
        } else {
            beginApplicationInstallation(applications, password: archivePassword)
        }
    }

    private func beginApplicationInstallation(_ entries: [ArchiveEntry], password: String?) {
        performFlowExtraction(entries, title: "正在准备安装应用", password: password) { [weak self] urls, stage in
            self?.finishApplicationInstallation(urls, stage: stage)
        }
    }

    private func finishApplicationInstallation(_ stagedURLs: [URL], stage: URL) {
        defer { try? FileManager.default.removeItem(at: stage) }
        let fileManager = FileManager.default
        let applicationsDirectory = ApplicationKitPaths.userApplications
        do {
            try fileManager.createDirectory(at: applicationsDirectory, withIntermediateDirectories: true)
        } catch {
            alert = AppAlert(title: "应用没有安装", message: "无法打开当前用户的“应用程序”文件夹：\(error.localizedDescription)")
            return
        }
        var installed: [URL] = []
        var existing = 0
        var failures: [String] = []
        for source in stagedURLs where FlowActionPlanner.isApplication(ArchiveEntry(path: source.lastPathComponent, isDirectory: true)) {
            let destination = applicationsDirectory.appendingPathComponent(source.lastPathComponent, isDirectory: true)
            if fileManager.fileExists(atPath: destination.path) {
                existing += 1
                continue
            }
            do {
                try fileManager.copyItem(at: source, to: destination)
                installed.append(destination)
            } catch {
                failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            alert = AppAlert(title: installed.isEmpty ? "应用没有安装" : "部分应用没有安装", message: failures.prefix(4).joined(separator: "\n"))
        }
        if !installed.isEmpty {
            let suffix = existing > 0 ? "，另有 \(existing) 个已存在" : ""
            showNotice("已安装 \(installed.count) 个应用\(suffix)", revealURL: installed.first ?? applicationsDirectory)
        } else if failures.isEmpty && existing > 0 {
            showNotice("所选 \(existing) 个应用已经安装", revealURL: applicationsDirectory)
        }
    }

    private func performFlowExtraction(_ entries: [ArchiveEntry], title: String, password: String?, finish: @escaping @MainActor ([URL], URL) -> Void) {
        guard let listing, operation == nil, !entries.isEmpty else { return }
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        operation = OperationState(title: title, detail: entries.count == 1 ? entries[0].name : "已选择 \(entries.count) 个项目")
        let stage = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenzipFlow", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
                    return try ArchiveService.extract(listing, entries: entries, to: stage, password: password, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else {
                    try? FileManager.default.removeItem(at: stage)
                    return
                }
                self.activeHandle = nil
                self.operation = nil
                finish(result.extractedURLs, stage)
            } catch {
                try? FileManager.default.removeItem(at: stage)
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError { return }
                if self.isPasswordError(error) {
                    let wrong = { if case .wrongPassword? = error as? ArchiveError { return true }; return false }()
                    self.archivePassword = nil
                    self.requestPassword(title: wrong ? "密码不正确" : "输入密码以继续", message: "输入正确密码后，会继续准备刚才所选的字体或应用。") { [weak self] next in
                        self?.archivePassword = next
                        self?.performFlowExtraction(entries, title: title, password: next, finish: finish)
                    }
                    return
                }
                self.alert = AppAlert(title: "无法准备所选项目", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Extraction

    func extractAll() {
        guard !isBusy, let listing else { return }
        guard let destination = chooseExtractionDestination(suggestedName: listing.url.deletingPathExtension().lastPathComponent) else { return }
        if listing.containsEncryptedEntries && archivePassword == nil {
            requestPassword(title: "输入解压密码", message: "这个压缩包里有加密内容。输入密码后继续解压。") { [weak self] password in
                self?.archivePassword = password
                if let listing = self?.listing {
                    self?.performExtraction(listing: listing, entries: nil, to: destination, password: password)
                }
            }
        } else {
            performExtraction(listing: listing, entries: nil, to: destination, password: archivePassword)
        }
    }

    func extractSelected() {
        guard !isBusy else { return }
        let selected = selectedEntries
        guard !selected.isEmpty else { return }
        guard let destination = chooseExtractionDestination(suggestedName: selected.count == 1 ? selected[0].name : "所选文件") else { return }
        if selected.contains(where: { $0.encrypted }) && archivePassword == nil {
            requestPassword(title: "输入解压密码", message: "所选文件已加密。输入密码后继续解压。") { [weak self] password in
                self?.archivePassword = password
                if let listing = self?.listing {
                    self?.performExtraction(listing: listing, entries: selected, to: destination, password: password)
                }
            }
        } else {
            if let listing { performExtraction(listing: listing, entries: selected, to: destination, password: archivePassword) }
        }
    }

    private func chooseExtractionDestination(suggestedName: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "解压到哪里"
        panel.message = "选择一个现有文件夹。同名文件会自动保留两份，不会覆盖。"
        panel.prompt = "解压到这里"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = rootArchiveURL?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func isTransientExtractionDestination(_ destination: URL) -> Bool {
        let candidate = destination.standardizedFileURL.resolvingSymlinksInPath().path
        let transitents = ([activeTemporaryDirectory] + archiveTrail.map(\.temporaryDirectory)).compactMap { $0 }
        return transitents.contains { directory in
            let root = directory.standardizedFileURL.resolvingSymlinksInPath().path
            return candidate == root || candidate.hasPrefix(root + "/")
        }
    }

    private func performExtraction(listing: ArchiveListing, entries: [ArchiveEntry]?, to destination: URL, password: String?) {
        guard !isLoadingArchive, operation == nil else { return }
        guard !isTransientExtractionDestination(destination) else {
            alert = AppAlert(title: "请选择其它解压位置", message: "这个文件夹是嵌套归档的临时浏览副本，离开后会被自动清理。请选择原压缩包所在的文件夹或其它稳定位置。")
            return
        }
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        operation = OperationState(title: entries == nil ? "正在全部解压" : "正在解压所选项目", detail: destination.lastPathComponent)

        Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.extract(listing, entries: entries, to: destination, password: password, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                self.showNotice("已解压 \(result.extractedURLs.count) 个项目到“\(destination.lastPathComponent)”", revealURL: result.extractedURLs.first ?? destination)
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError { return }
                if let archiveError = error as? ArchiveError,
                   archiveError == .passwordRequired || archiveError == .wrongPassword {
                    self.archivePassword = nil
                    let wrong = archiveError == .wrongPassword
                    self.requestPassword(title: wrong ? "密码不正确" : "输入解压密码", message: "输入正确密码后，会继续解压到刚才选择的位置。") { [weak self] password in
                        self?.archivePassword = password
                        self?.performExtraction(listing: listing, entries: entries, to: destination, password: password)
                    }
                    return
                }
                self.alert = AppAlert(title: "解压没有完成", message: error.localizedDescription)
            }
        }
    }

    func cancelOperation() {
        activeHandle?.cancel()
        operation?.detail = "正在取消…"
    }

    // MARK: - Creating

    func createArchive(_ configuration: NewArchiveConfiguration) {
        guard operation == nil, !isLoadingArchive else {
            alert = AppAlert(title: "先完成当前任务", message: "压缩包仍在读取或当前操作尚未结束。等它完成后再创建新的压缩包。")
            return
        }
        noticeTask?.cancel()
        notice = nil
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        operation = OperationState(title: "正在创建 \(configuration.format.title) 压缩包", detail: configuration.destination.lastPathComponent)

        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.createArchive(
                        sources: configuration.sources,
                        destination: configuration.destination,
                        format: configuration.format,
                        level: configuration.level,
                        password: configuration.password,
                        volumeMegabytes: configuration.volumeMegabytes,
                        excludeMacMetadata: configuration.excludeMacMetadata,
                        handle: handle
                    )
                }.value
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                self.showNotice("已创建“\(configuration.destination.lastPathComponent)”", revealURL: configuration.destination.deletingLastPathComponent())
                let firstVolume = URL(fileURLWithPath: configuration.destination.path + ".001")
                guard AppSettings.shared.autoOpenCreatedArchive else { return }
                let openedURL = configuration.volumeMegabytes != nil && FileManager.default.fileExists(atPath: firstVolume.path)
                    ? firstVolume
                    : configuration.destination
                self.open(openedURL, password: configuration.password)
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError { return }
                self.alert = AppAlert(title: "没有创建成功", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Editing existing archives

    func addFilesToArchive() {
        guard !isBusy, let listing, canEditCurrentArchive else { return }
        let panel = NSOpenPanel()
        panel.title = "添加到“\(listing.url.lastPathComponent)”"
        panel.message = "选择要加入压缩包的文件或文件夹"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls.filter { $0.standardizedFileURL != listing.url.standardizedFileURL }
        guard !urls.isEmpty else { return }

        if listing.containsEncryptedEntries && archivePassword == nil {
            requestPassword(title: "输入压缩包密码", message: "修改加密压缩包前，需要先解锁它。") { [weak self] password in
                self?.archivePassword = password
                self?.performUpdate(.add(urls), password: password)
            }
        } else {
            performUpdate(.add(urls), password: archivePassword)
        }
    }

    func addDroppedURLs(_ urls: [URL]) {
        guard !isBusy, let listing, canEditCurrentArchive else { return }
        let cleaned = urls.filter { $0.standardizedFileURL != listing.url.standardizedFileURL }
        guard !cleaned.isEmpty else { return }
        if listing.containsEncryptedEntries && archivePassword == nil {
            requestPassword(title: "输入压缩包密码", message: "修改加密压缩包前，需要先解锁它。") { [weak self] password in
                self?.archivePassword = password
                self?.performUpdate(.add(cleaned), password: password)
            }
        } else {
            performUpdate(.add(cleaned), password: archivePassword)
        }
    }

    func requestRemoveSelected() {
        guard !isBusy else { return }
        let selected = selectedEntries
        guard !selected.isEmpty, canEditCurrentArchive else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = selected.count == 1 ? "从压缩包中移除“\(selected[0].name)”？" : "从压缩包中移除所选 \(selected.count) 个项目？"
        alert.informativeText = "这次修改会保存到原压缩包。解压到电脑上的文件不会受影响。"
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        if selected.contains(where: { $0.encrypted }), archivePassword == nil {
            requestPassword(title: "输入压缩包密码", message: "删除内容前，需要先解锁这个压缩包。") { [weak self] password in
                self?.archivePassword = password
                self?.performUpdate(.remove(selected), password: password)
            }
        } else {
            performUpdate(.remove(selected), password: archivePassword)
        }
    }

    private func performUpdate(_ action: ArchiveUpdateAction, password: String?) {
        guard !isBusy, let current = listing else { return }
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        let isAdd: Bool
        if case .add = action { isAdd = true } else { isAdd = false }
        operation = OperationState(title: isAdd ? "正在向压缩包添加文件" : "正在从压缩包移除项目", detail: current.url.lastPathComponent)

        Task { [weak self] in
            do {
                let refreshed = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.updateArchive(at: current.url, action: action, password: password, handle: handle)
                    return try ArchiveService.listArchive(at: current.url, password: password, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                self.apply(refreshed, password: password, resetNavigation: false)
                self.showNotice(isAdd ? "文件已添加到压缩包" : "所选项目已从压缩包移除", revealURL: refreshed.url)
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError { return }
                if let archiveError = error as? ArchiveError,
                   archiveError == .passwordRequired || archiveError == .wrongPassword {
                    self.archivePassword = nil
                    let wrong = archiveError == .wrongPassword
                    self.requestPassword(title: wrong ? "密码不正确" : "输入压缩包密码", message: "输入正确密码后，会继续保存刚才的修改。") { [weak self] password in
                        self?.archivePassword = password
                        self?.performUpdate(action, password: password)
                    }
                    return
                }
                self.alert = AppAlert(title: "压缩包没有更新成功", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Finder extension actions

    func extractFromFinder(_ archiveURL: URL, chooseDestination: Bool) {
        guard operation == nil, !isLoadingArchive else {
            alert = AppAlert(title: "先完成当前任务", message: "还有压缩包正在读取或解压任务正在进行，完成后再使用访达菜单。")
            return
        }
        let archiveURL = archiveURL.standardizedFileURL
        NSApp.activate(ignoringOtherApps: true)

        let destination: URL
        if chooseDestination {
            let panel = NSOpenPanel()
            panel.title = "选择解压位置"
            panel.message = "选择“\(archiveURL.lastPathComponent)”要解压到的文件夹。"
            panel.prompt = "解压到这里"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.directoryURL = archiveURL.deletingLastPathComponent()
            guard panel.runModal() == .OK, let selected = panel.url else { return }
            destination = selected
        } else {
            destination = uniqueFinderExtractionDirectory(for: archiveURL)
        }
        prepareAndExtractFromFinder(archiveURL, to: destination, password: nil)
    }

    private func prepareAndExtractFromFinder(_ archiveURL: URL, to destination: URL, password: String?) {
        guard operation == nil else { return }
        let handle = ArchiveProcessHandle()
        activeHandle = handle
        operation = OperationState(title: "正在准备从访达解压", detail: archiveURL.lastPathComponent)

        Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.listArchive(at: archiveURL, password: password, handle: handle)
                }.value
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                self.apply(listed, password: password, resetNavigation: true)

                if listed.containsEncryptedEntries && password == nil {
                    self.requestPassword(title: "输入解压密码", message: "这个压缩包里有加密内容。输入密码后继续解压到“\(destination.lastPathComponent)”。") { [weak self] entered in
                        guard let self else { return }
                        self.archivePassword = entered
                        self.performExtraction(listing: listed, entries: nil, to: destination, password: entered)
                    }
                    return
                }
                self.performExtraction(listing: listed, entries: nil, to: destination, password: password)
            } catch {
                guard let self, self.activeHandle === handle else { return }
                self.activeHandle = nil
                self.operation = nil
                if let archiveError = error as? ArchiveError, case .cancelled = archiveError { return }
                if let archiveError = error as? ArchiveError,
                   archiveError == .passwordRequired || archiveError == .wrongPassword {
                    let wrong = archiveError == .wrongPassword
                    self.requestPassword(title: wrong ? "密码不正确" : "输入解压密码", message: "输入正确密码后继续解压到“\(destination.lastPathComponent)”。") { [weak self] entered in
                        self?.archivePassword = entered
                        self?.prepareAndExtractFromFinder(archiveURL, to: destination, password: entered)
                    }
                    return
                }
                self.alert = AppAlert(title: "无法从访达解压", message: error.localizedDescription)
            }
        }
    }

    func compressFromFinder(_ urls: [URL], format: CreatedArchiveFormat) {
        guard !urls.isEmpty else { return }
        guard operation == nil, !isLoadingArchive else {
            alert = AppAlert(title: "先完成当前任务", message: "还有压缩或解压任务正在进行，完成后再使用访达菜单。")
            return
        }
        let urls = urls.map(\.standardizedFileURL)
        let directory = urls[0].deletingLastPathComponent()
        let stem: String
        if urls.count == 1 {
            let url = urls[0]
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if isDirectory.boolValue {
                stem = url.lastPathComponent
            } else {
                let withoutExtension = url.deletingPathExtension().lastPathComponent
                stem = withoutExtension.isEmpty ? url.lastPathComponent : withoutExtension
            }
        } else {
            stem = "新建归档"
        }
        let desired = directory.appendingPathComponent("\(stem).\(format.filenameExtension)")
        let destination = uniqueFinderFileURL(desired)
        NSApp.activate(ignoringOtherApps: true)
        createArchive(NewArchiveConfiguration(
            sources: urls,
            destination: destination,
            format: format,
            level: .balanced,
            password: nil,
            volumeMegabytes: nil
        ))
    }

    private func uniqueFinderExtractionDirectory(for archiveURL: URL) -> URL {
        let kind = ArchiveKind.detect(from: archiveURL)
        var stem = archiveURL.deletingPathExtension().lastPathComponent
        if kind.isCompressedTar && stem.lowercased().hasSuffix(".tar") {
            stem = String(stem.dropLast(4))
        }
        if stem.isEmpty { stem = "解压文件" }
        let parent = archiveURL.deletingLastPathComponent()
        var candidate = parent.appendingPathComponent(stem, isDirectory: true)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(stem) \(index)", isDirectory: true)
            index += 1
        }
        return candidate
    }

    private func uniqueFinderFileURL(_ desired: URL) -> URL {
        guard FileManager.default.fileExists(atPath: desired.path) else { return desired }
        let directory = desired.deletingLastPathComponent()
        let name = desired.lastPathComponent
        let compound = [".tar.gz", ".tar.bz2", ".tar.xz"]
        let lower = name.lowercased()
        var stem = name
        var suffix = ""
        if let match = compound.first(where: { lower.hasSuffix($0) }) {
            stem = String(name.dropLast(match.count))
            suffix = String(name.suffix(match.count))
        } else {
            let ns = name as NSString
            suffix = "." + ns.pathExtension
            stem = ns.deletingPathExtension
        }
        var index = 2
        while true {
            let candidate = directory.appendingPathComponent("\(stem) \(index)\(suffix)")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    // MARK: - Prompt and notices

    func submitPassword(_ password: String) {
        guard let prompt = passwordPrompt else { return }
        passwordPrompt = nil
        prompt.action(password)
    }

    func cancelPasswordPrompt() {
        passwordPrompt = nil
        isQuickPreviewPresented = false
        discardPendingNested()
    }

    private func discardPendingNested() {
        if let pendingNested {
            try? FileManager.default.removeItem(at: pendingNested.artifact.directory)
            self.pendingNested = nil
        }
    }

    /// Cancels extraction and removes decrypted/temporary copies before quit.
    func prepareForTermination() {
        activeHandle?.cancel()
        dismissHoverPreview()
        QuickLookPageLoader.shared.removeAll()
        resetPreview()
        thumbnailTasks.values.forEach { $0.cancel() }
        thumbnailHandles.values.forEach { $0.cancel() }
        discardPendingNested()
        cleanupArchiveTemps()
        archiveTrail = []
        activeTemporaryDirectory = nil
    }

    private func requestPassword(title: String, message: String, action: @escaping (String) -> Void) {
        passwordPrompt = PasswordPrompt(title: title, message: message, action: action)
    }

    private func showNotice(_ message: String, revealURL: URL?) {
        noticeTask?.cancel()
        notice = Notice(message: message, revealURL: revealURL)
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func dismissNotice() {
        noticeTask?.cancel()
        notice = nil
    }
}

private func == (lhs: ArchiveError, rhs: ArchiveError) -> Bool {
    switch (lhs, rhs) {
    case (.passwordRequired, .passwordRequired), (.wrongPassword, .wrongPassword), (.cancelled, .cancelled), (.unsafeEntries, .unsafeEntries):
        return true
    default:
        return false
    }
}
