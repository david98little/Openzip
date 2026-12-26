import AppKit
import ArchiveCore
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct ThumbnailImageBox: @unchecked Sendable {
    let image: NSImage
}

enum ArchiveThumbnailPolicy {
    static let maximumFileSize: UInt64 = 80 * 1024 * 1024
    static let maximumConcurrentJobs = 3

    private static let extraImageExtensions: Set<String> = [
        "avif", "jfif", "psd", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"
    ]
    private static let extraVideoExtensions: Set<String> = [
        "mkv", "avi", "webm", "mpeg", "mpg", "3gp", "mts", "m2ts"
    ]
    private static let officeExtensions: Set<String> = [
        "doc", "docx", "docm", "dot", "dotx", "xls", "xlsx", "xlsm", "ppt", "pptx", "pptm",
        "pages", "numbers", "key", "rtf", "rtfd", "odt", "ods", "odp", "epub"
    ]

    static func supports(_ entry: ArchiveEntry) -> Bool {
        guard !entry.isDirectory, !entry.isUnsafe, entry.size > 0, entry.size <= maximumFileSize else {
            return false
        }
        let ext = entry.fileExtension
        guard !ext.isEmpty else { return false }
        if PreviewInspector.imageExtensions.contains(ext)
            || PreviewInspector.pdfExtensions.contains(ext)
            || PreviewInspector.videoExtensions.contains(ext)
            || PreviewInspector.audioExtensions.contains(ext)
            || PreviewInspector.textExtensions.contains(ext)
            || extraImageExtensions.contains(ext)
            || extraVideoExtensions.contains(ext)
            || officeExtensions.contains(ext) {
            return true
        }
        guard let type = UTType(filenameExtension: ext) else { return false }
        return [UTType.image, .pdf, .movie, .audio, .audiovisualContent, .presentation, .spreadsheet, .font, .rtf, .html]
            .contains { type.conforms(to: $0) }
    }
}

/// Turns one archived file into a Quick Look thumbnail. The gate keeps large
/// folders from launching an unbounded number of extraction and rendering jobs.
actor ArchiveThumbnailRenderer {
    static let shared = ArchiveThumbnailRenderer()

    private var activeJobs = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func acquireSlot() async {
        if activeJobs < ArchiveThumbnailPolicy.maximumConcurrentJobs {
            activeJobs += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func releaseSlot() {
        if waiters.isEmpty {
            activeJobs -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }

    func render(
        entry: ArchiveEntry,
        in listing: ArchiveListing,
        password: String?,
        handle: ArchiveProcessHandle
    ) async -> ThumbnailImageBox? {
        await acquireSlot()
        defer { releaseSlot() }
        guard !Task.isCancelled else { return nil }

        let fileManager = FileManager.default
        guard let artifact = try? ArchiveService.preparePreview(
            for: entry,
            in: listing,
            password: password,
            handle: handle
        ) else { return nil }
        defer { try? fileManager.removeItem(at: artifact.directory) }
        guard !Task.isCancelled else { return nil }

        let request = QLThumbnailGenerator.Request(
            fileAt: artifact.fileURL,
            size: CGSize(width: 144, height: 144),
            scale: 2,
            representationTypes: .thumbnail
        )
        let image: NSImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                    continuation.resume(returning: representation?.nsImage)
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(request)
        }
        guard !Task.isCancelled, let image else { return nil }
        return ThumbnailImageBox(image: image)
    }
}

struct ArchiveEntryIcon: View {
    enum Style {
        case list
        case grid
    }

    @EnvironmentObject private var store: ArchiveStore
    @EnvironmentObject private var settings: AppSettings
    let entry: ArchiveEntry
    let style: Style
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let image = settings.showThumbnails ? store.thumbnail(for: entry) : nil
        ZStack {
            if let image {
                fittedThumbnail(image)
                    .transition(.opacity)
            } else {
                FileGlyph(entry: entry, size: style == .list ? 30 : 66)
            }
        }
        .frame(width: style == .list ? 30 : 96, height: style == .list ? 30 : 76)
        .animation(.easeOut(duration: 0.18), value: image != nil)
        .task(id: "\(store.thumbnailGeneration.uuidString):\(entry.id):\(settings.showThumbnails):\(image == nil ? "pending" : "ready")") {
            store.requestThumbnail(for: entry)
        }
    }

    @ViewBuilder
    private func fittedThumbnail(_ image: NSImage) -> some View {
        let maxWidth: CGFloat = style == .list ? 30 : 96
        let maxHeight: CGFloat = style == .list ? 30 : 76
        let width = max(image.size.width, 1)
        let height = max(image.size.height, 1)
        let factor = min(maxWidth / width, maxHeight / height)
        let fittedWidth = width * factor
        let fittedHeight = height * factor
        let radius: CGFloat = style == .list ? 5 : 10
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: fittedWidth, height: fittedHeight)
            .background(Color.white)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    Color.black.opacity(colorScheme == .dark ? 0.26 : 0.11),
                    lineWidth: 0.65
                )
                .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}
