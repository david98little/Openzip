import Foundation

public struct TablePreview: Sendable {
    public let headers: [String]
    public let rows: [[String]]
    public let totalRows: Int
    public let columnCount: Int
    public let truncated: Bool
    public let delimiterLabel: String

    public init(headers: [String], rows: [[String]], totalRows: Int, columnCount: Int, truncated: Bool, delimiterLabel: String) {
        self.headers = headers
        self.rows = rows
        self.totalRows = totalRows
        self.columnCount = columnCount
        self.truncated = truncated
        self.delimiterLabel = delimiterLabel
    }
}

public enum CSVTableParser {
    public static func parse(text: String, preferredDelimiter: Character? = nil, maximumRows: Int = 500, maximumColumns: Int = 64) -> TablePreview {
        var source = text
        if source.first == "\u{FEFF}" { source.removeFirst() }
        let delimiter = preferredDelimiter ?? detectDelimiter(in: source)
        let columnLimit = max(1, maximumColumns)
        var records: [[String]] = []
        var seenNonBlankRows = 0
        var columnsClipped = false
        var field = ""
        var row: [String] = []
        var inQuotes = false
        var index = source.startIndex
        var wasQuoted = false

        func finishField() {
            if row.count < columnLimit {
                row.append(field)
            } else {
                columnsClipped = true
            }
            field = ""
            wasQuoted = false
        }

        func finishRow() {
            let isBlank = row.isEmpty && field.isEmpty && !wasQuoted
            finishField()
            if !isBlank {
                // Retain only the header and preview rows; keep counting the
                // remaining records without accumulating unbounded memory.
                if seenNonBlankRows <= maximumRows {
                    records.append(row)
                }
                seenNonBlankRows += 1
            }
            row = []
        }

        while index < source.endIndex {
            let character = source[index]
            let next = source.index(after: index)

            if inQuotes {
                if character == "\"" {
                    if next < source.endIndex, source[next] == "\"" {
                        field.append("\"")
                        index = source.index(after: next)
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(character)
                }
                index = next
                continue
            }

            if character == "\"" && field.isEmpty {
                inQuotes = true
                wasQuoted = true
                index = next
                continue
            }
            if character == delimiter {
                finishField()
                index = next
                continue
            }
            if character == "\n" || character == "\r\n" || character == "\r" {
                finishRow()
                if character == "\r", next < source.endIndex, source[next] == "\n" {
                    index = source.index(after: next)
                } else {
                    index = next
                }
                continue
            }
            field.append(character)
            index = next
        }
        if !field.isEmpty || !row.isEmpty || wasQuoted || inQuotes {
            finishRow()
        }

        guard let first = records.first else {
            return TablePreview(headers: [], rows: [], totalRows: 0, columnCount: 0, truncated: false, delimiterLabel: label(for: delimiter))
        }
        let columnCount = records.map(\.count).max() ?? first.count
        var headers = first.map { sanitize($0) }
        while headers.count < columnCount { headers.append("列 \(headers.count + 1)") }
        for index in headers.indices where headers[index].isEmpty { headers[index] = "列 \(index + 1)" }

        let dataRecords = records.dropFirst()
        let totalRows = max(0, seenNonBlankRows - 1)
        let truncated = totalRows > maximumRows || columnsClipped
        var rows: [[String]] = []
        rows.reserveCapacity(dataRecords.count)
        for record in dataRecords.prefix(maximumRows) {
            var cells = record.map { sanitize($0) }
            if cells.count < columnCount { cells.append(contentsOf: Array(repeating: "", count: columnCount - cells.count)) }
            rows.append(cells)
        }
        return TablePreview(headers: headers, rows: rows, totalRows: totalRows, columnCount: columnCount, truncated: truncated, delimiterLabel: label(for: delimiter))
    }

    private static func sanitize(_ value: String) -> String {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.count > 4000 ? String(cleaned.prefix(4000)) + "…" : cleaned
    }

    private static func detectDelimiter(in text: String) -> Character {
        let lines = text.split(whereSeparator: \.isNewline).prefix(8)
        let candidates: [Character] = [",", "\t", ";", "|"]
        var best: Character = ","
        var bestScore = -1
        for candidate in candidates {
            var score = 0
            var consistency = 0
            var firstCount: Int?
            for line in lines {
                let count = countDelimiter(candidate, in: String(line))
                score += count
                if let firstCount {
                    if firstCount == count && count > 0 { consistency += 1 }
                } else {
                    firstCount = count
                }
            }
            let total = score + consistency * 2
            if total > bestScore {
                bestScore = total
                best = candidate
            }
        }
        return best
    }

    private static func countDelimiter(_ delimiter: Character, in line: String) -> Int {
        var count = 0
        var inQuotes = false
        for character in line {
            if character == "\"" { inQuotes.toggle() }
            if character == delimiter && !inQuotes { count += 1 }
        }
        return count
    }

    private static func label(for delimiter: Character) -> String {
        switch delimiter {
        case "\t": return "制表符分隔"
        case ";": return "分号分隔"
        case "|": return "竖线分隔"
        default: return "逗号分隔"
        }
    }
}
