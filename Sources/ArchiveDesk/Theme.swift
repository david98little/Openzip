import AppKit
import ArchiveCore
import SwiftUI

extension Color {
    /// Apple system blue. The brighter dark value keeps links and focus rings
    /// legible on navy glass, while the deeper light value gives white labels
    /// enough contrast on solid fills.
    static let brand = adaptive(light: (0.0, 0.443, 0.894), dark: (0.039, 0.518, 1.0))
    /// Solid accent behind white control glyphs and labels.
    static let brandFill = adaptive(light: (0.0, 0.443, 0.894), dark: (0.0, 0.443, 0.894))
    static let brandLight = Color(red: 0.086, green: 0.533, blue: 1.0)
    static let mint = Color(red: 0.12, green: 0.68, blue: 0.54)
    static let rose = Color(red: 0.93, green: 0.32, blue: 0.52)
    static let amber = Color(red: 0.98, green: 0.60, blue: 0.16)
    static let sky = Color(red: 0.18, green: 0.63, blue: 0.98)
    static let violet = Color(red: 0.51, green: 0.37, blue: 0.95)

    static let glassStroke = LinearGradient(
        colors: [Color.white.opacity(0.72), Color.white.opacity(0.14), Color.white.opacity(0.34)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let value = isDark ? dark : light
            return NSColor(srgbRed: value.0, green: value.1, blue: value.2, alpha: 1)
        })
    }
}

/// A nearly white canvas washed with pale Apple blue. Every surface uses only
/// this calm gradient; brand marks appear as foreground icons, never as a
/// giant line-art watermark behind interface content.
struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            let dark = colorScheme == .dark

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
    }
}

private struct GlassSurfaceModifier: ViewModifier {
    let radius: CGFloat
    var interactive = false
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            .overlay {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.34 : 0.72),
                                Color.white.opacity(0.05),
                                Color.white.opacity(colorScheme == .dark ? 0.12 : 0.28),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                    .allowsHitTesting(false)
            }
    }
}

private struct GlassInsetModifier: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.075 : 0.26),
                            Color.white.opacity(colorScheme == .dark ? 0.025 : 0.09),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.18 : 0.56),
                            Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.055),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            }
    }
}

extension View {
    /// Native macOS 27 Liquid Glass surface for floating panels and cards.
    func glassSurface(radius: CGFloat = 26, interactive: Bool = false) -> some View {
        modifier(GlassSurfaceModifier(radius: radius, interactive: interactive))
    }

    /// Compatibility name used by older view code in the project.
    func panelSurface(radius: CGFloat = 26) -> some View {
        glassSurface(radius: radius)
    }

    /// A lighter inset for controls or metadata placed on top of a glass panel.
    func glassInset(radius: CGFloat = 16) -> some View {
        modifier(GlassInsetModifier(radius: radius))
    }
}

struct WindowDragView: NSViewRepresentable {
    final class DragView: NSView {
        // Native dragging keeps the system's shadow and rounded silhouette in
        // step with the real window, instead of caching a separate fake shape.
        override var mouseDownCanMoveWindow: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

/// The actual selected app icon is reused inside welcome, creation and about
/// surfaces so there is only one brand mark in the product.
enum BrandAssets {
    static let icon: NSImage = {
        if let url = Bundle.main.url(forResource: "OpenzipIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApplication.shared.applicationIconImage
    }()

    /// Monochrome OZ wordmark for the menu bar. Template images let macOS tint
    /// the glyph white on dark menu bars and black on light ones.
    static let menuBarIcon = templateIcon(named: "MenuBarIcon", fallback: "shippingbox")
    /// Inverted pill shown while a Finder drag hovers over the status item.
    static let menuBarDropIcon = templateIcon(named: "MenuBarIcon-Active", fallback: "shippingbox.fill")

    private static func templateIcon(named name: String, fallback symbol: String) -> NSImage {
        let image: NSImage
        if let url = resourceURL(named: name), let loaded = NSImage(contentsOf: url) {
            image = loaded
            image.size = NSSize(width: 36, height: 24)
        } else {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Openzip") ?? NSImage()
            image.size = NSSize(width: 18, height: 18)
        }
        image.isTemplate = true
        return image
    }

    private static func resourceURL(named name: String) -> URL? {
        var bundles: [Bundle] = [.main]
        #if SWIFT_PACKAGE
        bundles.append(.module)
        #endif
        for bundle in bundles {
            if let url = bundle.url(forResource: name, withExtension: "png") { return url }
            if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "Resources") { return url }
        }
        return nil
    }
}

struct AppMark: View {
    var size: CGFloat = 72

    var body: some View {
        Image(nsImage: BrandAssets.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: Color.black.opacity(0.14), radius: size * 0.12, y: size * 0.055)
            .accessibilityHidden(true)
    }
}

struct ArchiveGlyph: View {
    let kind: ArchiveKind
    var size: CGFloat = 44

    private var colors: [Color] {
        switch kind.accent {
        case .violet: return [Color(red: 0.36, green: 0.68, blue: 1.0), Color(red: 0.07, green: 0.31, blue: 0.88)]
        case .rose: return [Color(red: 1.0, green: 0.48, blue: 0.67), Color(red: 0.80, green: 0.20, blue: 0.48)]
        case .amber: return [Color(red: 1.0, green: 0.74, blue: 0.30), Color(red: 0.94, green: 0.44, blue: 0.08)]
        case .sky: return [Color(red: 0.34, green: 0.72, blue: 1.0), Color(red: 0.06, green: 0.36, blue: 0.86)]
        case .graphite: return [Color(red: 0.47, green: 0.52, blue: 0.62), Color(red: 0.17, green: 0.20, blue: 0.29)]
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.38), Color.white.opacity(0.02), Color.black.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .overlay {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: size * 0.41, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.97))
                        .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(kind.shortLabel)
                        .font(.system(size: max(7, size * 0.165), weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.black.opacity(0.78))
                        .padding(.horizontal, size * 0.105)
                        .padding(.vertical, size * 0.048)
                        .background(Color.white.opacity(0.93), in: Capsule())
                        .padding(size * 0.068)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.42), lineWidth: 0.8)
                }
        }
        .frame(width: size, height: size)
        .shadow(color: colors.last!.opacity(0.24), radius: size * 0.18, y: size * 0.09)
        .accessibilityHidden(true)
    }
}

enum FileGlyphKind {
    case folder, image, map, text, code, font, pdf, archive, spreadsheet, video, audio, generic

    var symbol: String {
        switch self {
        case .folder: return "folder.fill"
        case .image: return "photo.fill"
        case .map: return "map.fill"
        case .text: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .font: return "textformat"
        case .pdf: return "doc.richtext.fill"
        case .archive: return "shippingbox.fill"
        case .spreadsheet: return "tablecells.fill"
        case .video: return "play.rectangle.fill"
        case .audio: return "waveform"
        case .generic: return "doc.fill"
        }
    }

    var color: Color {
        switch self {
        case .folder: return Color(red: 0.20, green: 0.55, blue: 0.98)
        case .image: return Color(red: 0.65, green: 0.36, blue: 0.94)
        case .map: return Color(red: 0.10, green: 0.57, blue: 0.52)
        case .text: return Color(red: 0.27, green: 0.50, blue: 0.90)
        case .code: return Color(red: 0.15, green: 0.68, blue: 0.50)
        case .font: return Color(red: 0.49, green: 0.36, blue: 0.92)
        case .pdf: return Color(red: 0.93, green: 0.28, blue: 0.33)
        case .archive: return Color(red: 0.95, green: 0.56, blue: 0.14)
        case .spreadsheet: return Color(red: 0.09, green: 0.67, blue: 0.56)
        case .video: return Color(red: 0.89, green: 0.32, blue: 0.64)
        case .audio: return Color(red: 0.96, green: 0.35, blue: 0.47)
        case .generic: return Color(red: 0.48, green: 0.53, blue: 0.64)
        }
    }
}

extension ArchiveEntry {
    var glyphKind: FileGlyphKind {
        if isDirectory { return .folder }
        let ext = fileExtension
        if PreviewInspector.imageExtensions.contains(ext) { return .image }
        if PreviewInspector.geoJSONExtensions.contains(ext) || name.lowercased().hasSuffix(".geo.json") { return .map }
        if PreviewInspector.markdownExtensions.contains(ext) { return .text }
        if PreviewInspector.fontExtensions.contains(ext) { return .font }
        if PreviewInspector.pdfExtensions.contains(ext) { return .pdf }
        if PreviewInspector.videoExtensions.contains(ext) || ["mkv", "avi", "webm", "mpeg", "mpg"].contains(ext) { return .video }
        if PreviewInspector.audioExtensions.contains(ext) { return .audio }
        if ["zip", "zipx", "7z", "rar", "tar", "gz", "tgz", "bz2", "xz", "dmg", "iso"].contains(ext) { return .archive }
        if ["xls", "xlsx", "numbers", "csv", "tsv"].contains(ext) { return .spreadsheet }
        if ["swift", "py", "js", "ts", "jsx", "tsx", "json", "xml", "html", "css", "sh", "zsh", "go", "rs", "java", "kt", "c", "cpp", "h", "hpp", "rb", "php", "sql"].contains(ext) { return .code }
        if PreviewInspector.textExtensions.contains(ext) || ["doc", "docx", "rtf", "pages", "md", "txt"].contains(ext) { return .text }
        return .generic
    }
}

struct FileGlyph: View {
    let entry: ArchiveEntry
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let kind = entry.glyphKind
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            kind.color.opacity(colorScheme == .dark ? 0.30 : 0.20),
                            kind.color.opacity(colorScheme == .dark ? 0.14 : 0.09),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(colorScheme == .dark ? 0.26 : 0.62), kind.color.opacity(0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            Image(systemName: kind.symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(kind.color)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if entry.encrypted {
                Image(systemName: "lock.fill")
                    .font(.system(size: max(7, size * 0.19), weight: .bold))
                    .foregroundStyle(.white)
                    .padding(size * 0.10)
                    .background(Color.orange, in: Circle())
                    .offset(x: size * 0.12, y: size * 0.12)
            }
        }
        .accessibilityHidden(true)
    }
}

enum InterfaceMetrics {
    // One shared height for primary circular icon buttons, the view-mode
    // track and full-size text actions across the titlebar and workspace.
    static let controlDiameter: CGFloat = 36
    static let actionButtonHeight: CGFloat = controlDiameter
    // Secondary controls nested inside a primary-height surface step inward
    // 2 pt on each side, so their fill never touches the outer outline.
    static let insetControlDiameter: CGFloat = controlDiameter - 4
    static let breadcrumbChipHeight: CGFloat = insetControlDiameter

    // The main window shares one continuous 32 pt outer curve across all four
    // corners. The inspector and its white card step inward 4 pt each: 28 pt
    // and 24 pt keep the three arcs concentric and visibly rounded.
    static let windowCornerRadius: CGFloat = 32

    // A native unified titlebar is 52 pt tall with its traffic lights centred
    // at y=26. Title and 36 pt toolbar controls share that horizontal axis,
    // leaving 8 pt of clear space above and below every control.
    static let topBarHeight: CGFloat = 52
    static let topBarCenterY: CGFloat = 26
    static let toolbarRowTopInset: CGFloat = topBarCenterY - controlDiameter / 2
    static let nativeControlsClearance: CGFloat = 86
    static let topBarTrailingInset: CGFloat = 30
    static let toolbarSpacing: CGFloat = 8

    // Workspace: the browser lives directly on the window surface; the tinted
    // inspector and its card reuse the native corner's curvature. Its title
    // sits in a 56 pt header with equal optical space above and below.
    static let contentHorizontalInset: CGFloat = 30
    static let browserTopInset: CGFloat = 51
    static let inspectorWidth: CGFloat = 324
    static let inspectorInset: CGFloat = 4
    static let inspectorCornerRadius: CGFloat = windowCornerRadius - inspectorInset
    static let inspectorCardInset: CGFloat = 4
    static let inspectorHeaderHeight: CGFloat = 56
    static let inspectorCardCornerRadius: CGFloat = inspectorCornerRadius - inspectorCardInset
    static let toolbarToInspectorGap: CGFloat = 24
}

/// A fixed-size circular Liquid Glass control. Giving the glass an explicit
/// `Circle` shape keeps it round even when macOS compresses a toolbar.
struct CircularGlassIcon: View {
    let symbol: String
    var diameter: CGFloat = InterfaceMetrics.controlDiameter
    var prominent = false
    var disabled = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: diameter * 0.37, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(prominent ? Color.white : Color.primary.opacity(disabled ? 0.34 : 0.84))
            .frame(width: diameter, height: diameter)
            .glassEffect(
                prominent
                    ? .regular.tint(Color.brandFill.opacity(0.96)).interactive()
                    : .regular.interactive(),
                in: Circle()
            )
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: prominent
                                ? [Color.white.opacity(0.62), Color.white.opacity(0.12), Color.white.opacity(0.28)]
                                : [Color.white.opacity(colorScheme == .dark ? 0.40 : 0.78), Color.white.opacity(0.08), Color.white.opacity(colorScheme == .dark ? 0.14 : 0.34)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: prominent ? Color.black.opacity(colorScheme == .dark ? 0.36 : 0.24) : Color.black.opacity(colorScheme == .dark ? 0.18 : 0.10),
                radius: prominent ? 7 : 5,
                y: 2
            )
            .contentShape(Circle())
            .accessibilityHidden(true)
    }
}

private struct CircularPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.snappy(duration: 0.14), value: configuration.isPressed)
    }
}

/// The single circular icon-button used in the toolbar, browser navigation,
/// inspectors, sheets and overlays.
struct IconButton: View {
    let symbol: String
    let help: String
    var diameter: CGFloat = InterfaceMetrics.controlDiameter
    var prominent = false
    var disabled = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            CircularGlassIcon(symbol: symbol, diameter: diameter, prominent: prominent, disabled: disabled)
        }
        .buttonStyle(CircularPressButtonStyle())
        .fixedSize()
        .disabled(disabled)
        .opacity(disabled ? 0.48 : 1)
        .scaleEffect(hovering && !disabled ? 1.045 : 1)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.16), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Full-size text action used by the inspector and preview controls. Its
/// height matches the primary circular controls so both share one rhythm.
struct GlassActionButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(
                prominent
                    ? Color.white.opacity(isEnabled ? 1 : 0.56)
                    : Color.primary.opacity(isEnabled ? 0.88 : 0.34)
            )
            .frame(minHeight: InterfaceMetrics.actionButtonHeight)
            .padding(.horizontal, 18)
            .glassEffect(
                prominent
                    ? .regular.tint(Color.brandFill.opacity(0.96)).interactive()
                    : .regular.interactive(),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: prominent
                                ? [Color.white.opacity(0.62), Color.white.opacity(0.12), Color.white.opacity(0.28)]
                                : [Color.white.opacity(colorScheme == .dark ? 0.40 : 0.74), Color.white.opacity(0.08), Color.white.opacity(colorScheme == .dark ? 0.14 : 0.30)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: prominent ? Color.black.opacity(colorScheme == .dark ? 0.40 : 0.26) : Color.black.opacity(colorScheme == .dark ? 0.18 : 0.09),
                radius: prominent ? 9 : 5,
                y: prominent ? 4 : 2
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1) : 0.46)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.14), value: configuration.isPressed)
    }
}

struct CapsuleDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.075))
            .frame(height: 1)
            .allowsHitTesting(false)
    }
}

enum Formatters {
    static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    static let date: DateFormatter = {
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

    static func fileDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return self.date.string(from: date)
    }
}
