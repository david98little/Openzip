import ArchiveCore
import Foundation
import os
import SwiftUI

let quickLookLogger = Logger(subsystem: "local.david.openzip.quicklook", category: "preview")

struct QuickBreadcrumb: Identifiable {
    let name: String
    let path: String
    var id: String { path }
}

@MainActor
final class QuickLookModel: ObservableObject {
    @Published var archiveURL: URL?
    @Published var listing: ArchiveListing?
    @Published var currentDirectory = ""
    @Published var backStack: [String] = []
    @Published var searchText = ""
    @Published var selectedEntryID: String?
    @Published var payload: PreviewPayload?
    @Published var previewFileURL: URL?
    @Published var isLoadingArchive = true
    @Published var isLoadingPreview = false
    @Published var errorMessage: String?
    @Published var needsPassword = false
    @Published var passwordWasWrong = false
    @Published var passwordMessage = ""

    private var archivePassword: String?
    private var entryIndex: [String: ArchiveEntry] = [:]
    private var archiveGeneration = 0
    private var previewGeneration = 0

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayedEntries: [ArchiveEntry] {
        guard let listing else { return [] }
        let entries = isSearching ? listing.matches(query: searchText) : listing.entries(in: currentDirectory)
        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    var selectedEntry: ArchiveEntry? {
        guard let selectedEntryID else { return nil }
        return entryIndex[selectedEntryID]
    }

    var breadcrumbs: [QuickBreadcrumb] {
        var result: [QuickBreadcrumb] = []
        var built = ""
        for component in currentDirectory.split(separator: "/") {
            built = built.isEmpty ? String(component) : built + "/" + component
            result.append(QuickBreadcrumb(name: String(component), path: built))
        }
        return result
    }

    func open(_ url: URL) {
        quickLookLogger.info("Open archive request")
        archiveURL = url.standardizedFileURL
        listing = nil
        entryIndex = [:]
        currentDirectory = ""
        backStack = []
        searchText = ""
        selectedEntryID = nil
        payload = nil
        previewFileURL = nil
        errorMessage = nil
        needsPassword = false
        passwordWasWrong = false
        passwordMessage = ""
        archivePassword = nil
        loadArchive()
    }

    private func loadArchive() {
        guard let url = archiveURL else { return }
        guard NativeArchiveReader.supports(url) else {
            isLoadingArchive = false
            errorMessage = NativeArchiveReader.supportedFormatMessage(for: url)
            return
        }
        archiveGeneration += 1
        let generation = archiveGeneration
        isLoadingArchive = true
        errorMessage = nil
        needsPassword = false
        passwordWasWrong = false

        Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try NativeArchiveReader.listArchive(at: url)
                }.value
                guard let self, generation == self.archiveGeneration else { return }
                quickLookLogger.info("Archive listed: \(listed.entries.count, privacy: .public) entries")
                self.isLoadingArchive = false
                self.listing = listed
                self.archivePassword = nil
                self.entryIndex = Dictionary(uniqueKeysWithValues: listed.entries.map { ($0.path, $0) })
                self.backStack = []
                self.searchText = ""

                let root = self.sorted(listed.entries(in: ""))
                if root.count == 1, root[0].isDirectory {
                    self.currentDirectory = root[0].path
                } else {
                    self.currentDirectory = ""
                }
                if let first = self.displayedEntries.first(where: { !$0.isDirectory }) {
                    self.select(first)
                } else {
                    self.selectedEntryID = nil
                    self.payload = nil
                }
            } catch {
                guard let self, generation == self.archiveGeneration else { return }
                quickLookLogger.error("Archive open failed: \(String(describing: error), privacy: .public)")
                self.isLoadingArchive = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func sorted(_ values: [ArchiveEntry]) -> [ArchiveEntry] {
        values.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func click(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            navigate(to: entry.path, rememberingCurrent: true)
        } else {
            select(entry)
        }
    }

    func navigate(to path: String, rememberingCurrent: Bool) {
        if isSearching { searchText = "" }
        if rememberingCurrent && path != currentDirectory {
            backStack.append(currentDirectory)
        }
        currentDirectory = path
        selectedEntryID = nil
        payload = nil
        previewFileURL = nil
        isLoadingPreview = false
        previewGeneration += 1
        if let first = displayedEntries.first(where: { !$0.isDirectory }) {
            select(first)
        }
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        currentDirectory = previous
        selectedEntryID = nil
        payload = nil
        previewFileURL = nil
        if let first = displayedEntries.first(where: { !$0.isDirectory }) {
            select(first)
        }
    }

    func goUp() {
        guard !currentDirectory.isEmpty else { return }
        let parent = (currentDirectory as NSString).deletingLastPathComponent
        navigate(to: parent, rememberingCurrent: true)
    }

    private func select(_ entry: ArchiveEntry) {
        selectedEntryID = entry.id
        loadPreview(for: entry)
    }

    private func loadPreview(for entry: ArchiveEntry) {
        guard let listing else { return }
        previewGeneration += 1
        let generation = previewGeneration
        payload = nil
        previewFileURL = nil
        isLoadingPreview = false

        if entry.isUnsafe {
            payload = .unsupported("这个项目可能指向压缩包以外的位置，已阻止预览。")
            return
        }
        if entry.encrypted {
            isLoadingPreview = false
            payload = .unsupported("这个文件已加密。系统空格预览暂不支持解密，请用 Openzip 打开并输入密码。")
            return
        }

        isLoadingPreview = true
        Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) { () -> (FilePreviewArtifact, PreviewPayload) in
                    let artifact = try NativeArchiveReader.preparePreview(for: entry, in: listing)
                    let payload = PreviewInspector.inspect(fileURL: artifact.fileURL, name: entry.name)
                    return (artifact, payload)
                }.value
                guard let self, generation == self.previewGeneration else { return }
                quickLookLogger.debug("Preview ready")
                self.isLoadingPreview = false
                self.previewFileURL = result.0.fileURL
                self.payload = result.1
            } catch {
                guard let self, generation == self.previewGeneration else { return }
                quickLookLogger.error("Preview failed: \(String(describing: error), privacy: .public)")
                self.isLoadingPreview = false
                self.payload = .unsupported(error.localizedDescription)
            }
        }
    }

    func submitPassword(_ password: String) {
        _ = password
    }
}
