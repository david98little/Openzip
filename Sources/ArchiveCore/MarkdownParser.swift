import Foundation

public struct MarkdownPreview: Sendable {
    public let source: String
    public let truncated: Bool

    public init(source: String, truncated: Bool = false) {
        self.source = source
        self.truncated = truncated
    }
}

public struct MarkdownDocument: Sendable {
    public let blocks: [MarkdownBlock]

    public init(blocks: [MarkdownBlock]) {
        self.blocks = blocks
    }
}

public struct MarkdownListItem: Sendable, Identifiable {
    public let id: Int
    public let text: String
    public let depth: Int
    public let order: Int?
    public let checked: Bool?

    public init(id: Int, text: String, depth: Int, order: Int?, checked: Bool?) {
        self.id = id
        self.text = text
        self.depth = depth
        self.order = order
        self.checked = checked
    }
}

public enum MarkdownAlignment: Sendable {
    case leading, center, trailing
}

public struct MarkdownTable: Sendable {
    public let headers: [String]
    public let rows: [[String]]
    public let alignments: [MarkdownAlignment]

    public init(headers: [String], rows: [[String]], alignments: [MarkdownAlignment]) {
        self.headers = headers
        self.rows = rows
        self.alignments = alignments
    }
}

public enum MarkdownBlock: Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, text: String)
    case quote(String)
    case list([MarkdownListItem])
    case table(MarkdownTable)
    case rule
}

public enum MarkdownParser {
    public static func parse(_ source: String) -> MarkdownDocument {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var index = 0
        var listID = 0

        while index < lines.count {
            let raw = lines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                index += 1
                continue
            }

            if let openingFence = fenceMarker(raw) {
                var codeLines: [String] = []
                index += 1
                while index < lines.count {
                    if isClosingFence(lines[index], opener: openingFence) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                let language = openingFence.language.isEmpty ? nil : openingFence.language
                blocks.append(.code(language: language, text: codeLines.joined(separator: "\n")))
                continue
            }

            if let heading = atxHeading(line) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if index + 1 < lines.count, isSetextUnderline(lines[index + 1]) {
                let level = lines[index + 1].trimmingCharacters(in: .whitespaces).hasPrefix("=") ? 1 : 2
                blocks.append(.heading(level: level, text: line))
                index += 2
                continue
            }

            if isRule(line) {
                blocks.append(.rule)
                index += 1
                continue
            }

            if isTableHeader(lines: lines, at: index) {
                let headers = splitTableRow(lines[index])
                let separator = splitTableRow(lines[index + 1])
                let alignments: [MarkdownAlignment] = separator.map { cell in
                    let trimmed = cell.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix(":") && trimmed.hasSuffix(":") { return .center }
                    if trimmed.hasSuffix(":") { return .trailing }
                    return .leading
                }
                var rows: [[String]] = []
                index += 2
                while index < lines.count {
                    let rowLine = lines[index]
                    if rowLine.trimmingCharacters(in: .whitespaces).isEmpty || !rowLine.contains("|") { break }
                    var cells = splitTableRow(rowLine)
                    if cells.count < headers.count { cells.append(contentsOf: Array(repeating: "", count: headers.count - cells.count)) }
                    if cells.count > headers.count { cells = Array(cells.prefix(headers.count)) }
                    rows.append(cells)
                    index += 1
                }
                blocks.append(.table(MarkdownTable(headers: headers, rows: rows, alignments: alignments)))
                continue
            }

            if line.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var value = String(candidate.dropFirst())
                    if value.hasPrefix(" ") { value.removeFirst() }
                    // Nested quote markers are flattened into a single readable quote.
                    while value.hasPrefix(">") {
                        value.removeFirst()
                        if value.hasPrefix(" ") { value.removeFirst() }
                    }
                    quoteLines.append(value)
                    index += 1
                }
                blocks.append(.quote(quoteLines.joined(separator: "\n")))
                continue
            }

            if listItem(raw) != nil {
                var items: [MarkdownListItem] = []
                while index < lines.count {
                    let candidate = lines[index]
                    if let item = listItem(candidate) {
                        items.append(MarkdownListItem(id: listID, text: item.text, depth: item.depth, order: item.order, checked: item.checked))
                        listID += 1
                        index += 1
                        continue
                    }
                    let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty || startsBlock(lines: lines, at: index) { break }
                    // Plain lazy continuation lines belong to the previous item,
                    // but headings, fences, rules and tables start new blocks.
                    if let last = items.popLast() {
                        items.append(MarkdownListItem(id: last.id, text: last.text + " " + trimmed, depth: last.depth, order: last.order, checked: last.checked))
                        index += 1
                    } else {
                        break
                    }
                }
                if !items.isEmpty { blocks.append(.list(items)) }
                continue
            }

            if raw.hasPrefix("    ") || raw.hasPrefix("\t") {
                var codeLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.hasPrefix("    ") {
                        codeLines.append(String(candidate.dropFirst(4)))
                    } else if candidate.hasPrefix("\t") {
                        codeLines.append(String(candidate.dropFirst()))
                    } else if candidate.trimmingCharacters(in: .whitespaces).isEmpty {
                        codeLines.append("")
                    } else {
                        break
                    }
                    index += 1
                }
                while codeLines.last == "" { codeLines.removeLast() }
                blocks.append(.code(language: nil, text: codeLines.joined(separator: "\n")))
                continue
            }

            var paragraph: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { break }
                if !paragraph.isEmpty && startsBlock(lines: lines, at: index) { break }
                let hardBreak = candidate.hasSuffix("  ") || candidate.hasSuffix("\\")
                var part = trimmed
                if candidate.hasSuffix("\\") { part.removeLast(); part = part.trimmingCharacters(in: .whitespaces) }
                paragraph.append(hardBreak ? part + "\n" : part)
                index += 1
            }
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ").replacingOccurrences(of: " \n", with: "\n")))
            } else {
                index += 1
            }
        }
        return MarkdownDocument(blocks: blocks)
    }

    private struct FenceInfo {
        let character: Character
        let length: Int
        let language: String
    }

    private static func fenceMarker(_ raw: String) -> FenceInfo? {
        let leadingSpaces = raw.prefix { $0 == " " }.count
        guard leadingSpaces <= 3 else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let run = trimmed.prefix { $0 == first }.count
        guard run >= 3 else { return nil }
        let rawInfo = String(trimmed.dropFirst(run))
        // A backtick info string cannot itself contain a backtick; otherwise
        // ```inline code``` on one line would be mistaken for an opening fence.
        if first == "`" && rawInfo.contains("`") { return nil }
        let info = rawInfo.trimmingCharacters(in: .whitespaces)
        let language = info.split(separator: " ").first.map(String.init) ?? ""
        return FenceInfo(character: first, length: run, language: language)
    }

    private static func isClosingFence(_ raw: String, opener: FenceInfo) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, first == opener.character else { return false }
        let run = trimmed.prefix { $0 == first }.count
        guard run >= opener.length else { return false }
        return trimmed.dropFirst(run).allSatisfy { $0 == " " || $0 == "\t" }
    }

    private static func atxHeading(_ line: String) -> (level: Int, text: String)? {
        guard line.hasPrefix("#") else { return nil }
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let remainder = line.dropFirst(hashes)
        guard remainder.first == " " || remainder.first == "\t" else { return nil }
        var text = remainder.trimmingCharacters(in: .whitespaces)
        let trailingHashes = text.reversed().prefix { $0 == "#" }.count
        if trailingHashes > 0 {
            let cutoff = text.index(text.endIndex, offsetBy: -trailingHashes)
            if cutoff == text.startIndex {
                text = ""
            } else if text[text.index(before: cutoff)].isWhitespace {
                // CommonMark closing hashes only count after whitespace, so C# stays intact.
                text = String(text[..<cutoff])
            }
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return (hashes, text)
    }

    private static func isSetextUnderline(_ raw: String) -> Bool {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard line.count >= 2 else { return false }
        return line.allSatisfy { $0 == "=" } || line.allSatisfy { $0 == "-" }
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first, first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func isTableHeader(lines: [String], at index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        let header = lines[index]
        guard header.contains("|") else { return false }
        let cells = splitTableRow(lines[index + 1])
        guard !cells.isEmpty else { return false }
        let valid = cells.allSatisfy { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return false }
            var body = trimmed
            if body.hasPrefix(":") { body.removeFirst() }
            if body.hasSuffix(":") { body.removeLast() }
            return !body.isEmpty && body.allSatisfy { $0 == "-" }
        }
        return valid && splitTableRow(header).count == cells.count
    }

    private static func splitTableRow(_ raw: String) -> [String] {
        var line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("|") { line.removeFirst() }
        if line.hasSuffix("|") && !line.hasSuffix("\\|") { line.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        var inCode = false
        for character in line {
            if escaped {
                current.append(character)
                escaped = false
                continue
            }
            if character == "\\" {
                escaped = true
                current.append(character)
                continue
            }
            if character == "`" { inCode.toggle() }
            if character == "|" && !inCode {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func listItem(_ raw: String) -> (depth: Int, order: Int?, checked: Bool?, text: String)? {
        let leadingSpaces = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        var remainder = ""
        var order: Int?
        if let first = trimmed.first, first == "-" || first == "*" || first == "+" {
            let rest = trimmed.dropFirst()
            guard rest.first == " " || rest.first == "\t" else { return nil }
            remainder = rest.trimmingCharacters(in: .whitespaces)
        } else {
            let digits = trimmed.prefix { $0.isNumber }
            guard !digits.isEmpty, let number = Int(digits) else { return nil }
            let after = trimmed.dropFirst(digits.count)
            guard let delimiter = after.first, delimiter == "." || delimiter == ")" else { return nil }
            let rest = after.dropFirst()
            guard rest.first == " " || rest.first == "\t" else { return nil }
            order = number
            remainder = rest.trimmingCharacters(in: .whitespaces)
        }
        var checked: Bool?
        let lower = remainder.lowercased()
        if lower.hasPrefix("[ ] ") || lower == "[ ]" {
            checked = false
            remainder = String(remainder.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        } else if lower.hasPrefix("[x] ") || lower == "[x]" || lower.hasPrefix("[✓] ") {
            checked = true
            remainder = String(remainder.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        }
        return (min(4, leadingSpaces / 2), order, checked, remainder)
    }

    private static func startsBlock(lines: [String], at index: Int) -> Bool {
        let raw = lines[index]
        let line = raw.trimmingCharacters(in: .whitespaces)
        if fenceMarker(raw) != nil { return true }
        if atxHeading(line) != nil { return true }
        if isRule(line) { return true }
        if line.hasPrefix(">") { return true }
        if listItem(raw) != nil { return true }
        if raw.hasPrefix("    ") || raw.hasPrefix("\t") { return true }
        if index + 1 < lines.count, isSetextUnderline(lines[index + 1]) { return true }
        if raw.contains("|"), index + 1 < lines.count, isTableHeader(lines: lines, at: index) { return true }
        return false
    }
}
