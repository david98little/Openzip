import AppKit
import AVKit
import Combine
import PDFKit
import SwiftUI

public enum PreviewDensity: Sendable {
    case regular
    case compact
}

enum RichTheme {
    static let accent = Color(red: 0.0, green: 0.443, blue: 0.894)
    static let blue = Color(red: 0.16, green: 0.50, blue: 0.96)
    static let teal = Color(red: 0.08, green: 0.64, blue: 0.58)
    static let violet = Color(red: 0.50, green: 0.36, blue: 0.92)
    static let pink = Color(red: 0.91, green: 0.34, blue: 0.55)
    static let orange = Color(red: 0.96, green: 0.53, blue: 0.14)
    static let amber = Color(red: 0.90, green: 0.66, blue: 0.12)
    static let green = Color(red: 0.20, green: 0.64, blue: 0.37)

    static let geometryPalette: [Color] = [blue, teal, violet, pink, orange, green, amber, accent]

    static func cardFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.052) : Color.white.opacity(0.66)
    }

    static func subtleFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.032) : Color.black.opacity(0.025)
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.075)
    }
}

public struct RichPreviewView: View {
    public let payload: PreviewPayload?
    public let isLoading: Bool
    public let allowsInteraction: Bool
    public let density: PreviewDensity

    public init(payload: PreviewPayload?, isLoading: Bool = false, allowsInteraction: Bool = true, density: PreviewDensity = .regular) {
        self.payload = payload
        self.isLoading = isLoading
        self.allowsInteraction = allowsInteraction
        self.density = density
    }

    public var body: some View {
        ZStack {
            if isLoading {
                VStack(spacing: 11) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在准备预览…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else if let payload {
                switch payload {
                case .image(let url):
                    RichImageView(url: url, density: density)
                case .markdown(let preview):
                    MarkdownRendererView(preview: preview, allowsInteraction: allowsInteraction, density: density)
                case .code(let preview):
                    CodeRendererView(preview: preview, allowsInteraction: allowsInteraction, density: density)
                case .table(let preview):
                    TableRendererView(preview: preview, allowsInteraction: allowsInteraction, density: density)
                case .geoJSON(let preview):
                    GeoJSONRendererView(preview: preview, allowsInteraction: allowsInteraction, density: density)
                case .pdf(let url):
                    RichPDFView(url: url)
                case .video(let url):
                    RichVideoView(url: url)
                        .id(url)
                case .audio(let url):
                    RichAudioView(url: url, allowsInteraction: allowsInteraction, density: density)
                        .id(url)
                case .font(let catalog):
                    FontFaceRendererView(catalog: catalog, density: density)
                case .quickLook:
                    RichMessageView(
                        symbol: "doc.richtext",
                        title: "由系统快速查看呈现",
                        message: "Office、iWork、RTF 和电子书等文档由 macOS 的 Quick Look 负责渲染。"
                    )
                case .unsupported(let message):
                    RichMessageView(symbol: "eye.slash", title: "暂时无法预览", message: message)
                }
            } else {
                RichMessageView(symbol: "doc", title: "没有可显示的内容", message: "选择一个文件后，它的内容会显示在这里。")
            }
        }
    }
}

struct RichMessageView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(RichTheme.accent.opacity(0.09))
                    .frame(width: 62, height: 62)
                Image(systemName: symbol)
                    .font(.system(size: 25, weight: .regular))
                    .foregroundStyle(RichTheme.accent.opacity(0.78))
            }
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.9))
            Text(message)
                .font(.system(size: 12.5))
                .lineSpacing(3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct RichImageView: View {
    let url: URL
    let density: PreviewDensity
    @Environment(\.colorScheme) private var colorScheme

    private var image: NSImage? {
        NSImage(contentsOf: url)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(density == .compact ? 10 : 20)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.11), radius: 14, y: 6)
            } else {
                RichMessageView(symbol: "photo.badge.exclamationmark", title: "无法显示这张图片", message: "文件可能已经损坏，或者使用了当前系统不支持的图片编码。")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct RichPDFView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.pageShadowsEnabled = true
        view.backgroundColor = .clear
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}

struct RichVideoView: View {
    @State private var player: AVPlayer
    @State private var failed = false

    init(url: URL) {
        _player = State(initialValue: AVPlayer(url: url))
    }

    private var statusPublisher: AnyPublisher<AVPlayerItem.Status, Never> {
        if let item = player.currentItem {
            return item.publisher(for: \.status).eraseToAnyPublisher()
        }
        return Empty<AVPlayerItem.Status, Never>().eraseToAnyPublisher()
    }

    var body: some View {
        ZStack {
            if failed {
                RichMessageView(
                    symbol: "play.slash",
                    title: "无法播放这个视频",
                    message: "系统播放器不支持这种封装格式或视频编码。可在主窗口使用快速查看，或解压后用系统应用打开。"
                )
            } else {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(12)
            }
        }
        .onReceive(statusPublisher) { status in
            if status == .failed { failed = true }
        }
        .onDisappear { player.pause() }
    }
}

struct RichAudioView: View {
    let url: URL
    let allowsInteraction: Bool
    let density: PreviewDensity
    @State private var player: AVPlayer
    @State private var isPlaying = false
    @State private var failed = false
    @Environment(\.colorScheme) private var colorScheme

    init(url: URL, allowsInteraction: Bool, density: PreviewDensity) {
        self.url = url
        self.allowsInteraction = allowsInteraction
        self.density = density
        _player = State(initialValue: AVPlayer(url: url))
    }

    private var statusPublisher: AnyPublisher<AVPlayerItem.Status, Never> {
        if let item = player.currentItem {
            return item.publisher(for: \.status).eraseToAnyPublisher()
        }
        return Empty<AVPlayerItem.Status, Never>().eraseToAnyPublisher()
    }

    var body: some View {
        Group {
            if failed {
                RichMessageView(
                    symbol: "speaker.slash.fill",
                    title: "无法播放这段音频",
                    message: "系统播放器不支持这种音频编码，或者文件已经损坏。可以解压后用系统应用打开。"
                )
            } else {
                audioContent
            }
        }
        .onReceive(statusPublisher) { status in
            if status == .failed {
                isPlaying = false
                failed = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AVPlayerItemDidPlayToEndTimeNotification"), object: player.currentItem)) { _ in
            isPlaying = false
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AVPlayerItemFailedToPlayToEndTimeNotification"), object: player.currentItem)) { _ in
            isPlaying = false
            failed = true
        }
        .onDisappear {
            player.pause()
            isPlaying = false
        }
    }

    private var audioContent: some View {
        VStack(spacing: density == .compact ? 12 : 18) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [RichTheme.blue.opacity(0.22), RichTheme.violet.opacity(0.15)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: density == .compact ? 66 : 92, height: density == .compact ? 66 : 92)
                Image(systemName: "waveform")
                    .font(.system(size: density == .compact ? 26 : 36, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(RichTheme.accent)
            }
            VStack(spacing: 4) {
                Text(url.lastPathComponent)
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(isPlaying ? "正在播放音频" : "音频文件")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            if allowsInteraction {
                Button {
                    if isPlaying {
                        player.pause()
                        isPlaying = false
                    } else {
                        if let item = player.currentItem, item.currentTime() == item.duration {
                            player.seek(to: .zero)
                        }
                        player.play()
                        isPlaying = true
                    }
                } label: {
                    Label(isPlaying ? "暂停" : "播放音频", systemImage: isPlaying ? "pause.fill" : "play.fill")
                        .frame(minWidth: 112)
                }
                .buttonStyle(.plain)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 38)
                .background(
                    LinearGradient(colors: [Color(red: 0.10, green: 0.52, blue: 0.98), RichTheme.accent], startPoint: .top, endPoint: .bottom),
                    in: Capsule()
                )
                .shadow(color: RichTheme.accent.opacity(0.32), radius: 9, y: 4)
            }
        }
        .padding(22)
        .frame(maxWidth: 360)
        .padding(density == .compact ? 12 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    @ViewBuilder
    func richTextSelection(_ enabled: Bool) -> some View {
        if enabled {
            textSelection(.enabled)
        } else {
            self
        }
    }
}
