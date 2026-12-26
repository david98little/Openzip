import AppKit
import SwiftUI

struct MarkdownRendererView: View {
    let preview: MarkdownPreview
    let allowsInteraction: Bool
    let density: PreviewDensity
    @Environment(\.colorScheme) private var colorScheme

    private var document: MarkdownDocument { MarkdownParser.parse(preview.source) }

    var body: some View {
        let parsed = document
        Group {
            if parsed.blocks.isEmpty {
                RichMessageView(symbol: "doc.text", title: "这个 Markdown 文件是空的", message: "添加标题、段落、列表或代码块后，这里会显示排版后的内容。")
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: density == .compact ? 7 : 11) {
                        ForEach(Array(parsed.blocks.enumerated()), id: \.offset) { _, block in
                            blockView(block)
                        }
                        if preview.truncated {
                            Label("文件较长，只预览了开头部分", systemImage: "ellipsis.circle")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, density == .compact ? 13 : 24)
                    .padding(.vertical, density == .compact ? 12 : 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            heading(level: level, text: text)
        case .paragraph(let text):
            Text(inline(text))
                .font(.system(size: density == .compact ? 12.5 : 14))
                .lineSpacing(density == .compact ? 3 : 5)
                .foregroundStyle(Color.primary.opacity(0.88))
                .richTextSelection(allowsInteraction)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .code(let language, let text):
            MarkdownCodeBlockView(language: language, text: text, allowsInteraction: allowsInteraction, density: density)
        case .quote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(RichTheme.accent.opacity(0.72))
                    .frame(width: 3)
                Text(inline(text))
                    .font(.system(size: density == .compact ? 12.5 : 14))
                    .lineSpacing(4)
                    .foregroundStyle(Color.primary.opacity(0.72))
                    .richTextSelection(allowsInteraction)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, density == .compact ? 9 : 13)
            .background(RichTheme.accent.opacity(colorScheme == .dark ? 0.075 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .list(let items):
            VStack(alignment: .leading, spacing: density == .compact ? 4 : 6) {
                ForEach(items) { item in
                    listRow(item)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .table(let table):
            let alignments = table.alignments.map { alignment -> RichColumnAlignment in
                switch alignment {
                case .leading: return .leading
                case .center: return .center
                case .trailing: return .trailing
                }
            }
            RichTableView(
                headers: table.headers,
                rows: table.rows,
                alignments: alignments,
                showRowNumbers: false,
                numericAutoAlign: false,
                allowsInteraction: allowsInteraction,
                density: density
            )
        case .rule:
            Rectangle()
                .fill(Color.primary.opacity(0.09))
                .frame(height: 1)
                .padding(.vertical, density == .compact ? 2 : 5)
        }
    }

    private func heading(level: Int, text: String) -> some View {
        let compact = density == .compact
        let size: CGFloat
        let weight: Font.Weight
        switch level {
        case 1: size = compact ? 22 : 27; weight = .bold
        case 2: size = compact ? 17.5 : 21; weight = .bold
        case 3: size = compact ? 14.5 : 16.5; weight = .semibold
        case 4: size = compact ? 13 : 14.5; weight = .semibold
        default: size = compact ? 12.5 : 13.5; weight = .semibold
        }
        return Text(inline(text))
            .font(.system(size: size, weight: weight))
            .tracking(level <= 2 ? -0.3 : -0.1)
            .foregroundStyle(Color.primary.opacity(level <= 2 ? 0.96 : 0.88))
            .richTextSelection(allowsInteraction)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, level <= 2 ? (compact ? 2 : 6) : 1)
    }

    @ViewBuilder
    private func listRow(_ item: MarkdownListItem) -> some View {
        let compact = density == .compact
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Group {
                if let checked = item.checked {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: compact ? 11.5 : 13, weight: .medium))
                        .foregroundStyle(checked ? RichTheme.accent : Color.secondary.opacity(0.62))
                } else if let order = item.order {
                    Text("\(order).")
                        .font(.system(size: compact ? 11.5 : 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Circle()
                        .fill(RichTheme.accent.opacity(0.72))
                        .frame(width: compact ? 4 : 4.5, height: compact ? 4 : 4.5)
                        .offset(y: compact ? -3 : -4)
                }
            }
            .frame(width: item.order == nil ? 13 : 23, alignment: .trailing)
            Text(inline(item.text))
                .font(.system(size: compact ? 12.5 : 14))
                .lineSpacing(compact ? 2.5 : 4)
                .foregroundStyle(Color.primary.opacity(0.88))
                .richTextSelection(allowsInteraction)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(item.depth) * (compact ? 13 : 18))
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var attributed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let runs = attributed.runs.map { ($0.range, $0.inlinePresentationIntent) }
        for (range, intent) in runs {
            guard let intent else { continue }
            if intent.contains(.code) {
                attributed[range].font = .system(size: density == .compact ? 11.5 : 12.8, weight: .regular, design: .monospaced)
                attributed[range].foregroundColor = colorScheme == .dark
                    ? Color(red: 0.55, green: 0.78, blue: 1.0)
                    : Color(red: 0.0, green: 0.34, blue: 0.70)
                attributed[range].backgroundColor = RichTheme.accent.opacity(colorScheme == .dark ? 0.15 : 0.075)
            }
        }
        return attributed
    }
}

private struct MarkdownCodeBlockView: View {
    let language: String?
    let text: String
    let allowsInteraction: Bool
    let density: PreviewDensity
    @State private var copied = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(RichTheme.accent.opacity(0.88))
                Text((language?.isEmpty == false ? language! : "代码").uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if allowsInteraction {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(copied ? RichTheme.green : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.035))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(text.isEmpty ? " " : text)
                    .font(.system(size: density == .compact ? 11.3 : 12.5, design: .monospaced))
                    .lineSpacing(3)
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .richTextSelection(allowsInteraction)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.black.opacity(0.24) : Color.white.opacity(0.58))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(RichTheme.hairline(colorScheme), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
