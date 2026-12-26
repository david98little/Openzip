import SwiftUI

enum RichColumnAlignment {
    case leading, center, trailing
}

struct TableRendererView: View {
    let preview: TablePreview
    let allowsInteraction: Bool
    let density: PreviewDensity
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if density == .regular {
                HStack(spacing: 8) {
                    Label("数据表格", systemImage: "tablecells")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.82))
                    Text("\(preview.columnCount) 列 · \(preview.totalRows) 行")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Text(preview.delimiterLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(RichTheme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RichTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.09), in: Capsule())
                }
                .padding(.horizontal, 3)
            }
            if preview.headers.isEmpty {
                RichMessageView(symbol: "tablecells", title: "这个表格没有内容", message: "文件中没有可显示的表头或数据行。")
                    .frame(maxHeight: .infinity)
            } else {
                RichTableView(
                    headers: preview.headers,
                    rows: preview.rows,
                    alignments: Array(repeating: .leading, count: preview.columnCount),
                    showRowNumbers: true,
                    numericAutoAlign: true,
                    allowsInteraction: allowsInteraction,
                    density: density
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if preview.truncated || density == .compact {
                HStack(spacing: 5) {
                    Image(systemName: preview.truncated ? "info.circle" : "tablecells")
                    Text(preview.truncated
                         ? "共 \(preview.totalRows) 行，为保证流畅仅显示前 \(preview.rows.count) 行"
                         : "\(preview.columnCount) 列 · \(preview.totalRows) 行 · \(preview.delimiterLabel)")
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 3)
            }
        }
        .padding(.horizontal, density == .compact ? 10 : 16)
        .padding(.vertical, density == .compact ? 9 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct RichTableView: View {
    let headers: [String]
    let rows: [[String]]
    let alignments: [RichColumnAlignment]
    let showRowNumbers: Bool
    let numericAutoAlign: Bool
    let allowsInteraction: Bool
    let density: PreviewDensity
    @Environment(\.colorScheme) private var colorScheme

    private var compact: Bool { density == .compact }
    private var columnCount: Int { headers.count }
    private var rowHeight: CGFloat { compact ? 29 : 35 }
    private var headerHeight: CGFloat { compact ? 31 : 37 }
    private var rowNumberWidth: CGFloat { showRowNumbers ? (compact ? 38 : 46) : 0 }

    private var columnAlignments: [RichColumnAlignment] {
        (0..<columnCount).map { index in
            index < alignments.count ? alignments[index] : .leading
        }
    }

    private var columnWidths: [CGFloat] {
        let minimum: CGFloat = compact ? 74 : 92
        let maximum: CGFloat = compact ? 200 : 280
        let unit: CGFloat = compact ? 6.5 : 7.3
        return (0..<columnCount).map { column in
            var widest = displayWidth(headers[column])
            for row in rows.prefix(240) where column < row.count {
                widest = max(widest, displayWidth(row[column]))
            }
            let natural = CGFloat(min(widest, 36)) * unit + (compact ? 22 : 30)
            return min(maximum, max(minimum, natural))
        }
    }

    var body: some View {
        let widths = columnWidths
        let totalWidth = rowNumberWidth + widths.reduce(0, +)
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        rowView(row, index: rowIndex, widths: widths, isHeader: false)
                    }
                } header: {
                    rowView(headers, index: nil, widths: widths, isHeader: true)
                }
            }
            .frame(width: totalWidth, alignment: .leading)
            .background(colorScheme == .dark ? Color.white.opacity(0.035) : Color.white.opacity(0.76))
            .clipShape(RoundedRectangle(cornerRadius: compact ? 11 : 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 11 : 14, style: .continuous)
                    .strokeBorder(RichTheme.hairline(colorScheme), lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.14 : 0.045), radius: 8, y: 3)
            .padding(1)
        }
        .defaultScrollAnchor(.topLeading)
    }

    @ViewBuilder
    private func rowView(_ values: [String], index rowIndex: Int?, widths: [CGFloat], isHeader: Bool) -> some View {
        let height = isHeader ? headerHeight : rowHeight
        let striped = (rowIndex ?? 0).isMultiple(of: 2) == false
        HStack(spacing: 0) {
            if showRowNumbers {
                Text(rowIndex.map { String($0 + 1) } ?? "#")
                    .font(.system(size: compact ? 10 : 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary.opacity(0.78))
                    .frame(width: rowNumberWidth, height: height, alignment: .center)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.035 : 0.024))
            }
            ForEach(Array(widths.enumerated()), id: \.offset) { column, width in
                let value = column < values.count ? values[column] : ""
                let alignment = cellAlignment(value: value, column: column, isHeader: isHeader)
                Text(value.isEmpty ? "—" : value)
                    .font(.system(size: compact ? 11.3 : 12.2, weight: isHeader ? .semibold : .regular))
                    .foregroundStyle(
                        isHeader ? Color.primary.opacity(0.86) : Color.primary.opacity(value.isEmpty ? 0.28 : 0.84)
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(textAlignment(alignment))
                    .padding(.horizontal, compact ? 8 : 11)
                    .frame(width: width, height: height, alignment: frameAlignment(alignment))
                    .richTextSelection(allowsInteraction)
                    .help(value.count > 24 ? value : "")
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(RichTheme.hairline(colorScheme).opacity(0.7))
                            .frame(width: 0.6)
                    }
            }
        }
        .frame(width: rowNumberWidth + widths.reduce(0, +), height: height, alignment: .leading)
        .background {
            if isHeader {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(red: 0.095, green: 0.15, blue: 0.23), Color(red: 0.075, green: 0.12, blue: 0.185)]
                        : [RichTheme.accent.opacity(0.125), RichTheme.accent.opacity(0.075)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else if striped {
                Color.primary.opacity(colorScheme == .dark ? 0.026 : 0.02)
            } else {
                Color.clear
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(RichTheme.hairline(colorScheme).opacity(isHeader ? 1.0 : 0.65))
                .frame(height: isHeader ? 0.9 : 0.55)
        }
    }

    private func cellAlignment(value: String, column: Int, isHeader: Bool) -> RichColumnAlignment {
        if isHeader { return columnAlignments[column] }
        if columnAlignments[column] != .leading { return columnAlignments[column] }
        if numericAutoAlign && isNumeric(value) { return .trailing }
        return .leading
    }

    private func isNumeric(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 32 else { return false }
        var candidate = trimmed.replacingOccurrences(of: ",", with: "")
        if candidate.hasSuffix("%") { candidate.removeLast() }
        if candidate.hasPrefix("¥") || candidate.hasPrefix("$") || candidate.hasPrefix("€") || candidate.hasPrefix("£") {
            candidate.removeFirst()
        }
        guard let number = Double(candidate), number.isFinite else { return false }
        return true
    }

    private func displayWidth(_ value: String) -> Int {
        value.unicodeScalars.reduce(0) { total, scalar in
            total + (scalar.value > 0x2E80 ? 2 : 1)
        }
    }

    private func textAlignment(_ alignment: RichColumnAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func frameAlignment(_ alignment: RichColumnAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}
