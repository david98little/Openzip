import AppKit
import ArchiveCore
import QuickLookThumbnailing
import QuickLookUI
import SwiftUI

struct PreviewContentView: View {
    @EnvironmentObject private var store: ArchiveStore
    @Environment(\.colorScheme) private var colorScheme
    var entry: ArchiveEntry?

    var body: some View {
        ZStack {
            if store.isPreviewLoading {
                RichPreviewView(payload: nil, isLoading: true, density: .compact)
            } else if let payload = store.previewPayload {
                if case .quickLook(let url) = payload {
                    QuickLookPageView(url: url)
                } else {
                    RichPreviewView(payload: payload, density: .compact)
                }
            } else if let fileURL = store.previewFileURL {
                QuickLookPageView(url: fileURL)
            } else {
                fallback
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(colorScheme == .dark ? 0.045 : 0.15))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(colorScheme == .dark ? 0.20 : 0.55), Color.primary.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        }
    }

    private var fallback: some View {
        VStack(spacing: 12) {
            if let entry {
                FileGlyph(entry: entry, size: 50)
                Text(entry.isDirectory ? "文件夹" : (entry.fileExtension.isEmpty ? "文件" : entry.fileExtension.uppercased() + " 文件"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "eye")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Renders the complete first page as a high-resolution Quick Look thumbnail.
/// Embedding a scrolling QLPreviewView in a small pane keeps its document zoom
/// instead of fitting the page, which only exposes one corner of the document.
@MainActor
final class QuickLookPageLoader {
    static let shared = QuickLookPageLoader()

    private let cache = NSCache<NSURL, NSImage>()

    private init() {
        cache.countLimit = 12
    }

    func removeAll() {
        cache.removeAllObjects()
    }

    func cachedImage(for url: URL) -> NSImage? {
        cache.object(forKey: url.standardizedFileURL as NSURL)
    }

    func image(for url: URL) async -> NSImage? {
        let key = url.standardizedFileURL
        if let cached = cache.object(forKey: key as NSURL) { return cached }
        let request = QLThumbnailGenerator.Request(
            fileAt: key,
            size: CGSize(width: 900, height: 680),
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
        if let image { cache.setObject(image, forKey: key as NSURL) }
        return image
    }
}

struct QuickLookPageView: View {
    let url: URL
    var padding: CGFloat = 8
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: NSImage?
    @State private var loadedURL: URL?
    @State private var failedURL: URL?

    var body: some View {
        ZStack {
            if loadedURL == url, let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.13), radius: 12, y: 5)
                    .padding(padding)
                    .transition(.opacity)
            } else if failedURL == url {
                SystemQuickLookRepresentable(url: url, style: .compact)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .tint(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            if let cached = QuickLookPageLoader.shared.cachedImage(for: url) {
                image = cached
                loadedURL = url
                failedURL = nil
                return
            }
            image = nil
            loadedURL = nil
            failedURL = nil
            let loaded = await QuickLookPageLoader.shared.image(for: url)
            guard !Task.isCancelled else { return }
            if let loaded {
                image = loaded
                loadedURL = url
            } else {
                failedURL = url
            }
        }
        .animation(.easeOut(duration: 0.16), value: loadedURL)
    }
}

/// Embeds system Quick Look for larger interactive previews rendered by macOS
/// itself. Small inspector and hover panes use QuickLookPageView so the whole
/// first page stays visible.
struct SystemQuickLookRepresentable: NSViewRepresentable {
    let url: URL
    var style: QLPreviewViewStyle = .normal

    final class Coordinator {
        var url: URL?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), style: style)!
        view.autoresizingMask = [.width, .height]
        view.autostarts = false
        view.shouldCloseWithWindow = false
        view.previewItem = url as NSURL
        context.coordinator.url = url
        return view
    }

    func updateNSView(_ nsView: QLPreviewView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        nsView.previewItem = url as NSURL
    }

    static func dismantleNSView(_ nsView: QLPreviewView, coordinator: Coordinator) {
        nsView.close()
    }
}

struct UnsupportedPreviewView: View {
    let message: String
    let symbol: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 280)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
    }
}
