import AppKit
import ArchiveCore
import AVKit
import PDFKit
import SwiftUI

private let qlBrand = Color(red: 0.0, green: 0.443, blue: 0.894)
private let qlMint = Color(red: 0.12, green: 0.68, blue: 0.54)

private enum QuickBrandAssets {
    static let icon: NSImage = {
        if let url = Bundle.main.url(forResource: "OpenzipIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApplication.shared.applicationIconImage
    }()
}

struct QuickLookRootView: View {
    @ObservedObject var model: QuickLookModel

    var body: some View {
        ZStack {
            QuickLookBackground()
            if model.isLoadingArchive {
                VStack(spacing: 13) {
                    ProgressView()
                    Text("正在读取压缩包…")
                        .font(.system(size: 14, weight: .semibold))
                    if let name = model.archiveURL?.lastPathComponent {
                        Text(name)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(30)
                .frame(width: 280)
                .quickPanel()
            } else if let listing = model.listing {
                HStack(spacing: 12) {
                    QuickSidebar(model: model, listing: listing)
                        .frame(width: 306)
                    QuickPreviewPane(model: model)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(14)
            } else if model.needsPassword {
                QuickPasswordCard(model: model, compact: false)
                    .frame(width: 430)
            } else {
                QuickErrorView(message: model.errorMessage ?? "无法预览这个压缩包。", name: model.archiveURL?.lastPathComponent ?? "压缩包")
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .buttonBorderShape(.capsule)
    }
}

struct QuickLookBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let dark = colorScheme == .dark
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            ZStack {
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.027, green: 0.047, blue: 0.086), Color(red: 0.043, green: 0.078, blue: 0.141), Color(red: 0.027, green: 0.055, blue: 0.106)]
                        : [Color(red: 1.0, green: 1.0, blue: 1.0), Color(red: 0.972, green: 0.985, blue: 1.0), Color(red: 0.918, green: 0.953, blue: 1.0)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.30, green: 0.67, blue: 1.0).opacity(dark ? 0.17 : 0.12),
                        Color(red: 0.52, green: 0.79, blue: 1.0).opacity(dark ? 0.055 : 0.045),
                        Color.clear,
                    ],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: max(width, height) * 0.88
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }
}

struct QuickSidebar: View {
    @ObservedObject var model: QuickLookModel
    let listing: ArchiveListing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                QuickArchiveGlyph(kind: listing.kind, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(listing.url.lastPathComponent)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(listing.files.count) 个文件 · \(QuickFormatters.fileSize(listing.totalSize))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15)
            .frame(height: 68)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("搜索压缩包", text: $model.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !model.searchText.isEmpty {
                    Button {
                        model.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .quickInset(radius: 12)
            .padding(.horizontal, 13)

            HStack(spacing: 5) {
                QuickSmallButton(symbol: "chevron.left", help: "返回上一浏览位置", disabled: model.backStack.isEmpty) {
                    model.goBack()
                }
                QuickSmallButton(symbol: "arrow.up", help: "上一级文件夹", disabled: model.currentDirectory.isEmpty || model.isSearching) {
                    model.goUp()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if model.isSearching {
                            Label("搜索“\(model.searchText.trimmingCharacters(in: .whitespacesAndNewlines))”", systemImage: "magnifyingglass")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(qlBrand)
                                .padding(.horizontal, 8)
                                .frame(height: 26)
                                .background(qlBrand.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                        } else {
                            Button {
                                model.navigate(to: "", rememberingCurrent: true)
                            } label: {
                                Text("根目录")
                                    .font(.system(size: 11.5, weight: model.currentDirectory.isEmpty ? .semibold : .medium))
                            }
                            .buttonStyle(.plain)
                            ForEach(model.breadcrumbs) { component in
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.tertiary)
                                Button(component.name) {
                                    model.navigate(to: component.path, rememberingCurrent: true)
                                }
                                .font(.system(size: 11.5, weight: component.path == model.currentDirectory ? .semibold : .medium))
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 13)
            .frame(height: 42)

            Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)

            if model.displayedEntries.isEmpty {
                VStack(spacing: 11) {
                    Image(systemName: model.isSearching ? "doc.text.magnifyingglass" : "folder")
                        .font(.system(size: 29, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(model.isSearching ? "没有找到匹配的文件" : "这个文件夹是空的")
                        .font(.system(size: 13, weight: .semibold))
                    if model.isSearching {
                        Button("清空搜索") { model.searchText = "" }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(qlBrand)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.displayedEntries) { entry in
                            QuickEntryRow(entry: entry, selected: model.selectedEntryID == entry.id, showPath: model.isSearching) {
                                model.click(entry)
                            }
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 8)
                }
            }

            Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text(model.isSearching ? "找到 \(model.displayedEntries.count) 个结果" : "\(model.displayedEntries.count) 个项目")
                Spacer()
                Text("点击文件查看")
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 31)
        }
        .quickPanel(radius: 28)
    }
}

struct QuickEntryRow: View {
    let entry: ArchiveEntry
    let selected: Bool
    let showPath: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                QuickFileGlyph(entry: entry, size: 29)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if showPath && !entry.parentPath.isEmpty {
                        Text(entry.parentPath)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 4)
                if entry.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                } else {
                    Text(QuickFormatters.fileSize(entry.size))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 9)
            .frame(height: showPath ? 46 : 40)
            .foregroundStyle(Color.primary.opacity(selected ? 0.96 : 0.88))
            .glassEffect(
                selected
                    ? .regular.tint(qlBrand.opacity(0.28)).interactive()
                    : (hovering ? .regular.interactive() : .identity),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? qlBrand.opacity(0.62) : Color.clear, lineWidth: 1.1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}

struct QuickPreviewPane: View {
    @ObservedObject var model: QuickLookModel

    var body: some View {
        ZStack {
            if model.needsPassword {
                QuickPasswordCard(model: model, compact: true)
                    .frame(width: 390)
            } else if let entry = model.selectedEntry {
                VStack(spacing: 0) {
                    HStack(spacing: 11) {
                        QuickFileGlyph(entry: entry, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("\(entry.isDirectory ? "文件夹" : QuickFormatters.fileSize(entry.size)) · \(entry.parentPath.isEmpty ? "压缩包根目录" : entry.parentPath)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        if entry.encrypted {
                            Label("已加密", systemImage: "lock.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color.orange)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.orange.opacity(0.11), in: Capsule())
                        }
                        Text(model.archiveURL.map { ArchiveKind.detect(from: $0).shortLabel } ?? "归档")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(qlBrand)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(qlBrand.opacity(0.10), in: Capsule())
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 66)
                    Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)

                    QuickPayloadView(payload: model.payload, isLoading: model.isLoadingPreview, entry: entry)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1)
                    HStack(spacing: 7) {
                        Image(systemName: "eye")
                        Text("只读快速预览")
                        Spacer()
                        if let crc = entry.crc {
                            Text("CRC \(crc)")
                                .monospaced()
                        }
                        if let modified = entry.modified {
                            Text("·")
                            Text(QuickFormatters.formatDate(modified))
                        }
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 17)
                    .frame(height: 32)
                }
            } else {
                VStack(spacing: 13) {
                    ZStack {
                        Circle().fill(qlBrand.opacity(0.10)).frame(width: 82, height: 82)
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 31, weight: .light))
                            .foregroundStyle(qlBrand)
                    }
                    Text("选择左侧文件查看内容")
                        .font(.system(size: 15, weight: .semibold))
                    Text("图片、Markdown、GeoJSON、代码、表格、PDF、音视频可直接预览。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .quickPanel(radius: 28)
    }
}

struct QuickPayloadView: View {
    let payload: PreviewPayload?
    let isLoading: Bool
    let entry: ArchiveEntry?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.white.opacity(colorScheme == .dark ? 0.025 : 0.08)
            if isLoading {
                RichPreviewView(payload: nil, isLoading: true)
            } else if let payload {
                if case .quickLook = payload {
                    QuickUnsupportedView(
                        message: "这类文档或媒体容器由 Openzip 主窗口用系统 Quick Look 呈现，也可以解压后用系统应用打开。",
                        symbol: "doc.richtext"
                    )
                } else {
                    RichPreviewView(payload: payload, density: .regular)
                }
            } else {
                VStack(spacing: 12) {
                    if let entry { QuickFileGlyph(entry: entry, size: 64) }
                    Text("没有可显示的内容")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct QuickUnsupportedView: View {
    let message: String
    let symbol: String

    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(26)
    }
}

struct QuickPasswordCard: View {
    @ObservedObject var model: QuickLookModel
    let compact: Bool
    @State private var password = ""

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(qlBrand.opacity(0.11)).frame(width: 64, height: 64)
                Image(systemName: "lock.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(qlBrand)
            }
            .padding(.bottom, 14)
            Text(model.passwordWasWrong ? "密码不正确" : (compact ? "需要密码才能查看" : "这个压缩包需要密码"))
                .font(.system(size: 17, weight: .bold))
            Text(model.passwordMessage.isEmpty ? "输入正确密码后即可继续预览。" : model.passwordMessage)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .padding(.bottom, 15)
            SecureField("输入密码", text: $password)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 11)
                .frame(height: 38)
                .quickInset(radius: 12)
                .onSubmit(submit)
            Text("当前版本请使用英文字母、数字和符号组成的密码。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.top, 7)
            Button("解锁预览", action: submit)
                .buttonStyle(.glassProminent)
                .tint(qlBrand)
                .controlSize(.large)
                .disabled(password.isEmpty)
                .padding(.top, 15)
        }
        .padding(24)
        .quickPanel(radius: 26)
        .shadow(color: .black.opacity(0.18), radius: 26, y: 12)
        .onChange(of: model.passwordWasWrong) { _, wrong in
            if wrong { password = "" }
        }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        model.submitPassword(password)
    }
}

struct QuickErrorView: View {
    let message: String
    let name: String

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.orange.opacity(0.12)).frame(width: 78, height: 78)
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 31, weight: .medium))
                    .foregroundStyle(.orange)
            }
            Text("无法预览“\(name)”")
                .font(.system(size: 17, weight: .bold))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(36)
        .frame(width: 500)
        .quickPanel()
    }
}

struct QuickArchiveGlyph: View {
    let kind: ArchiveKind
    let size: CGFloat

    var body: some View {
        Image(nsImage: QuickBrandAssets.icon)
            .resizable()
            .interpolation(.high)
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.12), radius: size * 0.12, y: size * 0.05)
        .accessibilityHidden(true)
    }
}

struct QuickFileGlyph: View {
    let entry: ArchiveEntry
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let style = glyphStyle
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [style.color.opacity(colorScheme == .dark ? 0.30 : 0.20), style.color.opacity(colorScheme == .dark ? 0.14 : 0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.56), lineWidth: 0.7)
            Image(systemName: style.symbol)
                .font(.system(size: size * 0.47, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(style.color)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if entry.encrypted {
                Image(systemName: "lock.fill")
                    .font(.system(size: max(7, size * 0.20), weight: .bold))
                    .foregroundStyle(.white)
                    .padding(size * 0.10)
                    .background(Color.orange, in: Circle())
                    .offset(x: size * 0.10, y: size * 0.10)
            }
        }
    }

    private var glyphStyle: (symbol: String, color: Color) {
        if entry.isDirectory { return ("folder.fill", Color(red: 0.25, green: 0.57, blue: 0.98)) }
        let ext = entry.fileExtension
        if PreviewInspector.imageExtensions.contains(ext) { return ("photo.fill", Color(red: 0.69, green: 0.38, blue: 0.94)) }
        if PreviewInspector.geoJSONExtensions.contains(ext) || entry.name.lowercased().hasSuffix(".geo.json") { return ("map.fill", Color(red: 0.10, green: 0.56, blue: 0.50)) }
        if PreviewInspector.markdownExtensions.contains(ext) { return ("doc.text.fill", Color(red: 0.16, green: 0.50, blue: 0.96)) }
        if PreviewInspector.fontExtensions.contains(ext) { return ("textformat", Color(red: 0.50, green: 0.37, blue: 0.92)) }
        if PreviewInspector.pdfExtensions.contains(ext) { return ("doc.richtext.fill", Color(red: 0.92, green: 0.31, blue: 0.34)) }
        if PreviewInspector.videoExtensions.contains(ext) { return ("play.rectangle.fill", Color(red: 0.87, green: 0.36, blue: 0.65)) }
        if ["zip", "zipx", "7z", "rar", "tar", "gz", "tgz", "bz2", "xz", "dmg", "iso"].contains(ext) { return ("shippingbox.fill", Color.orange) }
        if ["csv", "tsv", "xls", "xlsx", "numbers"].contains(ext) { return ("tablecells.fill", Color(red: 0.14, green: 0.66, blue: 0.56)) }
        if ["swift", "py", "js", "ts", "json", "xml", "html", "css", "sh", "go", "rs", "java", "kt", "c", "cpp", "h"].contains(ext) { return ("chevron.left.forwardslash.chevron.right", Color(red: 0.22, green: 0.68, blue: 0.50)) }
        if PreviewInspector.textExtensions.contains(ext) { return ("doc.text.fill", Color(red: 0.30, green: 0.52, blue: 0.90)) }
        return ("doc.fill", Color(red: 0.52, green: 0.55, blue: 0.64))
    }
}

struct QuickSmallButton: View {
    let symbol: String
    let help: String
    var disabled = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(disabled ? 0.32 : 0.82))
                .frame(width: 30, height: 30)
                .glassEffect(.regular.interactive(), in: Circle())
                .overlay {
                    Circle().strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.28 : 0.66),
                        lineWidth: 0.75
                    )
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(disabled)
        .opacity(disabled ? 0.48 : 1)
        .scaleEffect(hovering && !disabled ? 1.05 : 1)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
        .help(help)
    }
}

struct QuickPDFView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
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

struct QuickVideoView: View {
    @State private var player: AVPlayer

    init(url: URL) {
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        VideoPlayer(player: player)
            .onDisappear { player.pause() }
    }
}

struct QuickPanelModifier: ViewModifier {
    var radius: CGFloat = 20
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .glassEffect(.regular.interactive(), in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(colorScheme == .dark ? 0.34 : 0.72), Color.white.opacity(0.05), Color.white.opacity(colorScheme == .dark ? 0.12 : 0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
            }
    }
}

private struct QuickInsetModifier: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape.fill(
                    LinearGradient(
                        colors: [Color.white.opacity(colorScheme == .dark ? 0.075 : 0.26), Color.white.opacity(colorScheme == .dark ? 0.025 : 0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.50), lineWidth: 0.8)
            }
    }
}

extension View {
    func quickPanel(radius: CGFloat = 20) -> some View {
        modifier(QuickPanelModifier(radius: radius))
    }

    func quickInset(radius: CGFloat = 16) -> some View {
        modifier(QuickInsetModifier(radius: radius))
    }
}

enum QuickFormatters {
    static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static func fileSize(_ value: UInt64) -> String {
        if value == 0 { return "零字节" }
        return bytes.string(fromByteCount: Int64(clamping: value))
    }

    static func formatDate(_ value: Date) -> String {
        dateFormatter.string(from: value)
    }
}
