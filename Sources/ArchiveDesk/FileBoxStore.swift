import AppKit
import ArchiveCore
import Foundation
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct FileBoxItem: Identifiable, Hashable {
    let path: String
    let isDirectory: Bool

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    init(path: String) {
        self.path = path
        var directory: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &directory)
        isDirectory = directory.boolValue
    }
}

struct FileBoxDestinationOption: Identifiable {
    let title: String
    let symbol: String
    let url: URL
    var id: String { url.path }
}

@MainActor
final class FileBoxStore: ObservableObject {
    static let shared = FileBoxStore()

    @Published private(set) var items: [FileBoxItem] = []
    @Published var selection = Set<String>()
    @Published private(set) var thumbnails: [String: NSImage] = [:]
    @Published private(set) var destination: URL
    @Published private(set) var canUndo = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var compressionInProgress = false

    private let itemsKey = "Openzip.FileBox.Paths"
    private let destinationKey = "Openzip.FileBox.Destination"
    private let defaults: UserDefaults
    private let maximumItems = 80
    private var undoStack: [(items: [FileBoxItem], selection: Set<String>)] = []
    private var thumbnailTasks: [String: Task<Void, Never>] = [:]
    private var thumbnailFailed = Set<String>()
    private var statusTask: Task<Void, Never>?

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedItems = defaults.stringArray(forKey: itemsKey) ?? []
        items = savedItems.prefix(maximumItems).map(FileBoxItem.init(path:))
        if let savedDestination = defaults.string(forKey: destinationKey), Self.isDirectory(URL(fileURLWithPath: savedDestination)) {
            destination = URL(fileURLWithPath: savedDestination).standardizedFileURL
        } else {
            destination = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
        }
        for item in items { requestThumbnail(for: item) }
    }

    var destinationTitle: String {
        let path = destination.standardizedFileURL.path
        if let match = Self.quickDestinations.first(where: { $0.url.standardizedFileURL.path == path }) {
            return match.title
        }
        return destination.lastPathComponent.isEmpty ? "保存位置" : destination.lastPathComponent
    }

    static var quickDestinations: [FileBoxDestinationOption] {
        let fileManager = FileManager.default
        var result: [FileBoxDestinationOption] = []
        let choices: [(FileManager.SearchPathDirectory, String, String)] = [
            (.downloadsDirectory, "下载", "arrow.down.circle.fill"),
            (.desktopDirectory, "桌面", "macwindow"),
            (.documentDirectory, "文稿", "doc.fill"),
            (.picturesDirectory, "图片", "photo.fill")
        ]
        for (directory, title, symbol) in choices {
            if let url = fileManager.urls(for: directory, in: .userDomainMask).first, isDirectory(url) {
                result.append(FileBoxDestinationOption(title: title, symbol: symbol, url: url.standardizedFileURL))
            }
        }
        return result
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue
    }

    // MARK: - Adding and selecting

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "放入文件盒"
        panel.message = "选择要暂存的文件或文件夹。它们会留在原位，文件盒只记住路径。"
        panel.prompt = "放入"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func add(_ urls: [URL]) {
        let fileManager = FileManager.default
        var newlyAdded: [FileBoxItem] = []
        for raw in urls {
            let url = raw.standardizedFileURL
            guard fileManager.fileExists(atPath: url.path) else { continue }
            if url.path == destination.standardizedFileURL.path { continue }
            let item = FileBoxItem(path: url.path)
            if items.contains(where: { $0.path == item.path }) { continue }
            guard items.count + newlyAdded.count < maximumItems else { break }
            newlyAdded.append(item)
        }
        guard !newlyAdded.isEmpty else { return }
        items.append(contentsOf: newlyAdded)
        undoStack.removeAll()
        canUndo = false
        selection = Set(newlyAdded.map(\.path))
        persistItems()
        for item in newlyAdded { requestThumbnail(for: item) }
        showStatus("已放入 \(newlyAdded.count) 个项目")
    }

    func toggleSelection(_ item: FileBoxItem, extending: Bool) {
        if extending {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
        } else {
            selection = [item.id]
        }
    }

    func selectOnly(_ item: FileBoxItem) {
        selection = [item.id]
    }

    var selectedItems: [FileBoxItem] {
        items.filter { selection.contains($0.id) }
    }

    /// The exact files a lightning action would compress right now. The button
    /// state and the operation share this predicate so they cannot disagree.
    var quickCompressionCandidates: [FileBoxItem] {
        (selection.isEmpty ? items : selectedItems).filter(\.exists)
    }

    var canQuickCompress: Bool { !quickCompressionCandidates.isEmpty }

    // MARK: - Removing and undo

    func removeSelected() {
        guard !selection.isEmpty else { return }
        let removed = selectedItems
        undoStack.append((items: items, selection: selection))
        if undoStack.count > 12 { undoStack.removeFirst() }
        items.removeAll { selection.contains($0.id) }
        selection.removeAll()
        canUndo = true
        for item in removed {
            thumbnailTasks[item.id]?.cancel()
            thumbnailTasks[item.id] = nil
            thumbnails.removeValue(forKey: item.id)
            thumbnailFailed.remove(item.id)
        }
        persistItems()
        showStatus("已从文件盒移除 \(removed.count) 项，原文件仍在原处")
    }

    func undoRemoval() {
        guard let snapshot = undoStack.popLast() else { return }
        items = snapshot.items
        selection = snapshot.selection
        canUndo = !undoStack.isEmpty
        persistItems()
        for item in items where thumbnails[item.id] == nil {
            thumbnailFailed.remove(item.id)
            requestThumbnail(for: item)
        }
        showStatus("已恢复刚才移除的项目")
    }

    // MARK: - Opening and compressing

    func open(_ item: FileBoxItem) {
        guard item.exists else {
            showStatus("找不到“\(item.name)”，它可能已被移动")
            return
        }
        NSWorkspace.shared.open(item.url)
    }

    func revealSelected() {
        let urls = selectedItems.filter(\.exists).map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func revealDestination() {
        guard Self.isDirectory(destination) else { return }
        NSWorkspace.shared.open(destination)
    }

    func setDestination(_ url: URL) {
        let normalized = url.standardizedFileURL
        guard Self.isDirectory(normalized) else { return }
        destination = normalized
        defaults.set(normalized.path, forKey: destinationKey)
    }

    func chooseDestinationFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择压缩包保存位置"
        panel.message = "文件盒的快速压缩会把新的 ZIP 保存到这里。"
        panel.prompt = "选择文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = destination
        if panel.runModal() == .OK, let url = panel.url { setDestination(url) }
    }

    func quickCompress(using store: ArchiveStore) {
        guard !store.isBusy else { return }
        let candidates = quickCompressionCandidates
        guard !candidates.isEmpty else {
            showStatus("所选项目已不在原位置，无法压缩")
            return
        }
        guard Self.isDirectory(destination) else {
            showStatus("保存位置不可用，请重新选择文件夹")
            return
        }
        let sources = candidates.map(\.url)
        let stem: String
        if sources.count == 1 {
            let first = sources[0]
            let raw = first.deletingPathExtension().lastPathComponent
            stem = raw.isEmpty ? "文件盒归档" : raw
        } else {
            stem = "文件盒归档"
        }
        let output = uniqueArchiveURL(stem: stem, directory: destination)
        let configuration = NewArchiveConfiguration(
            sources: sources,
            destination: output,
            format: .zip,
            level: .balanced,
            password: nil,
            volumeMegabytes: nil,
            excludeMacMetadata: true
        )
        compressionInProgress = true
        store.createArchive(configuration)
        showStatus("正在把 \(sources.count) 个项目压缩到“\(destinationTitle)”…", seconds: 12)
    }

    func finishCompression(success: Bool, message: String?) {
        guard compressionInProgress else { return }
        compressionInProgress = false
        if success {
            showStatus(message ?? "压缩完成", seconds: 5)
        } else {
            showStatus("压缩没有完成，请在主窗口查看原因", seconds: 6)
        }
    }

    private func uniqueArchiveURL(stem: String, directory: URL) -> URL {
        let fileManager = FileManager.default
        let initial = directory.appendingPathComponent("\(stem).zip")
        guard !fileManager.fileExists(atPath: initial.path) else {
            for index in 2...9999 {
                let candidate = directory.appendingPathComponent("\(stem) \(index).zip")
                if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            }
            return directory.appendingPathComponent("\(stem) \(UUID().uuidString).zip")
        }
        return initial
    }

    // MARK: - Thumbnails and persistence

    func retryThumbnailIfNeeded(for item: FileBoxItem) {
        guard thumbnails[item.id] == nil, thumbnailTasks[item.id] == nil else { return }
        thumbnailFailed.remove(item.id)
        requestThumbnail(for: item)
    }

    func requestThumbnail(for item: FileBoxItem) {
        guard !item.isDirectory, item.exists, thumbnails[item.id] == nil, !thumbnailFailed.contains(item.id), thumbnailTasks[item.id] == nil else { return }
        let id = item.id
        let url = item.url
        let ext = url.pathExtension.lowercased()
        let isImage = PreviewInspector.imageExtensions.contains(ext) || UTType(filenameExtension: ext)?.conforms(to: .image) == true
        if isImage {
            let task = Task { [weak self] in
                let image = await Task.detached(priority: .utility) { () -> NSImage? in
                    guard let source = NSImage(contentsOf: url), source.isValid else { return nil }
                    return source
                }.value
                guard let self, !Task.isCancelled else { return }
                self.thumbnailTasks[id] = nil
                if let image, self.items.contains(where: { $0.id == id }) {
                    self.thumbnails[id] = image
                } else {
                    self.thumbnailFailed.insert(id)
                }
            }
            thumbnailTasks[id] = task
            return
        }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 152, height: 152),
            scale: 2,
            representationTypes: .thumbnail
        )
        let task = Task { [weak self] in
            let image: NSImage? = await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                        continuation.resume(returning: representation?.nsImage)
                    }
                }
            } onCancel: {
                QLThumbnailGenerator.shared.cancel(request)
            }
            guard let self, !Task.isCancelled else { return }
            self.thumbnailTasks[id] = nil
            if let image, self.items.contains(where: { $0.id == id }) {
                self.thumbnails[id] = image
            } else {
                self.thumbnailFailed.insert(id)
            }
        }
        thumbnailTasks[id] = task
    }

    private func persistItems() {
        defaults.set(items.map(\.path), forKey: itemsKey)
    }

    private func showStatus(_ message: String, seconds: Double = 3.4) {
        statusTask?.cancel()
        statusMessage = message
        statusTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }
}
