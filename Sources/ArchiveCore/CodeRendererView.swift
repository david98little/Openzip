import SwiftUI

struct CodeRendererView: View {
    let preview: CodePreview
    let allowsInteraction: Bool
    let density: PreviewDensity
    @Environment(\.colorScheme) private var colorScheme

    private var compact: Bool { density == .compact }

    var body: some View {
        if preview.language == .plain {
            plainText
        } else {
            codeSurface
        }
    }

    private var plainText: some View {
        ScrollView(.vertical) {
            Text(preview.text.isEmpty ? " " : preview.text)
                .font(.system(size: compact ? 12.5 : 13.8))
                .lineSpacing(compact ? 3.5 : 5.5)
                .foregroundStyle(Color.primary.opacity(0.88))
                .richTextSelection(allowsInteraction)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compact ? 13 : 24)
                .padding(.vertical, compact ? 12 : 20)
            if preview.truncated {
                Label("文件较长，仅预览开头部分", systemImage: "ellipsis.circle")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var codeSurface: some View {
        let highlighted = SyntaxHighlighter.highlight(preview.text, language: preview.language, dark: colorScheme == .dark)
        let digits = max(2, String(preview.lineCount).count)
        let gutterWidth = CGFloat(digits) * 7.3 + (compact ? 18 : 24)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(RichTheme.accent)
                Text(preview.language.displayName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.82))
                if preview.truncated {
                    Text("· 仅显示开头")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 8)
                Text("\(preview.lineCount) 行")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, compact ? 10 : 14)
            .frame(height: compact ? 30 : 34)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.035))

            Rectangle()
                .fill(RichTheme.hairline(colorScheme))
                .frame(height: 0.7)

            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 0) {
                    Text((1...max(1, preview.lineCount)).map(String.init).joined(separator: "\n"))
                        .font(.system(size: compact ? 10.2 : 11.3, weight: .regular, design: .monospaced))
                        .foregroundStyle(.secondary.opacity(0.58))
                        .multilineTextAlignment(.trailing)
                        .lineSpacing(compact ? 3 : 4.5)
                        .padding(.vertical, compact ? 10 : 14)
                        .padding(.horizontal, 7)
                        .frame(minWidth: gutterWidth, alignment: .trailing)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.028 : 0.022))

                    Rectangle()
                        .fill(RichTheme.hairline(colorScheme).opacity(0.75))
                        .frame(width: 0.7)
                        .padding(.vertical, 0)

                    Text(highlighted)
                        .font(.system(size: compact ? 11.3 : 12.6, weight: .regular, design: .monospaced))
                        .lineSpacing(compact ? 3 : 4.5)
                        .richTextSelection(allowsInteraction)
                        .fixedSize(horizontal: true, vertical: true)
                        .padding(.horizontal, compact ? 11 : 15)
                        .padding(.vertical, compact ? 10 : 14)
                }
                .frame(minHeight: 96, alignment: .topLeading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous)
                .fill(colorScheme == .dark ? Color(red: 0.045, green: 0.065, blue: 0.098) : Color.white.opacity(0.78))
        )
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous)
                .strokeBorder(RichTheme.hairline(colorScheme), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.16 : 0.04), radius: 10, y: 4)
        .padding(.horizontal, compact ? 10 : 16)
        .padding(.vertical, compact ? 9 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum SyntaxHighlighter {
    private enum TokenKind {
        case plain, keyword, typeName, string, key, number, comment, attribute, punctuation
    }

    private struct Token {
        let text: String
        let kind: TokenKind
    }

    static func highlight(_ source: String, language: CodeLanguage, dark: Bool) -> AttributedString {
        guard language != .plain else { return AttributedString(source) }
        // Bound both scanning and the number of attributed runs. Extremely long
        // or dense minified files keep readable plain text after the budget.
        let budget = 40_000
        let characters = Array(source.prefix(budget))
        let count = characters.count
        var tokens: [Token] = []
        tokens.reserveCapacity(max(16, count / 4))
        var index = 0

        func emit(_ kind: TokenKind, _ start: Int, _ end: Int) {
            guard end > start else { return }
            tokens.append(Token(text: String(characters[start..<end]), kind: kind))
        }

        func matches(_ literal: String, at position: Int) -> Bool {
            let value = Array(literal)
            guard position + value.count <= count else { return false }
            for offset in value.indices where characters[position + offset] != value[offset] { return false }
            return true
        }

        func nextNonWhitespace(after position: Int) -> Character? {
            var cursor = position
            while cursor < count, characters[cursor].isWhitespace { cursor += 1 }
            return cursor < count ? characters[cursor] : nil
        }

        let slashComments: Set<CodeLanguage> = [.swift, .javascript, .typescript, .c, .cpp, .csharp, .java, .kotlin, .go, .rust, .php, .css]
        let hashComments: Set<CodeLanguage> = [.python, .ruby, .shell, .yaml, .toml]
        let blockComments: Set<CodeLanguage> = [.swift, .javascript, .typescript, .c, .cpp, .csharp, .java, .kotlin, .go, .rust, .php, .css, .sql]
        let backtickLanguages: Set<CodeLanguage> = [.javascript, .typescript, .shell, .go, .sql, .css]
        let keywords = keywordSet(for: language)

        while index < count {
            let character = characters[index]

            if character.isWhitespace {
                let start = index
                while index < count, characters[index].isWhitespace { index += 1 }
                emit(.plain, start, index)
                continue
            }

            if language == .html || language == .markup {
                if matches("<!--", at: index) {
                    let start = index
                    index += 4
                    while index < count, !matches("-->", at: index) { index += 1 }
                    if index < count { index += 3 }
                    emit(.comment, start, index)
                    continue
                }
                if character == "<" {
                    emit(.punctuation, index, index + 1)
                    index += 1
                    if index < count, characters[index] == "/" || characters[index] == "!" || characters[index] == "?" {
                        emit(.punctuation, index, index + 1)
                        index += 1
                    }
                    let nameStart = index
                    while index < count, isIdentifierPart(characters[index]) || characters[index] == ":" || characters[index] == "-" { index += 1 }
                    emit(.keyword, nameStart, index)
                    while index < count, characters[index] != ">" {
                        let current = characters[index]
                        if current.isWhitespace {
                            let start = index
                            while index < count, characters[index].isWhitespace { index += 1 }
                            emit(.plain, start, index)
                        } else if current == "\"" || current == "'" {
                            let start = index
                            index = consumeString(characters, from: index, quote: current, allowNewline: true)
                            emit(.string, start, index)
                        } else if current == "=" || current == "/" || current == "?" {
                            emit(.punctuation, index, index + 1)
                            index += 1
                        } else if isIdentifierStart(current) {
                            let start = index
                            while index < count, isIdentifierPart(characters[index]) || characters[index] == "-" || characters[index] == ":" { index += 1 }
                            emit(.attribute, start, index)
                        } else {
                            emit(.plain, index, index + 1)
                            index += 1
                        }
                    }
                    if index < count, characters[index] == ">" {
                        emit(.punctuation, index, index + 1)
                        index += 1
                    }
                    continue
                }
                if character == "&" {
                    let start = index
                    while index < count, characters[index] != ";", index - start < 10, !characters[index].isWhitespace { index += 1 }
                    if index < count, characters[index] == ";" { index += 1 }
                    emit(.number, start, index)
                    continue
                }
            }

            if (language == .sql && matches("--", at: index)) || (slashComments.contains(language) && matches("//", at: index)) {
                let start = index
                while index < count, characters[index] != "\n" { index += 1 }
                emit(.comment, start, index)
                continue
            }
            if hashComments.contains(language), character == "#" {
                let start = index
                while index < count, characters[index] != "\n" { index += 1 }
                emit(.comment, start, index)
                continue
            }
            if blockComments.contains(language), matches("/*", at: index) {
                let start = index
                index += 2
                while index < count, !matches("*/", at: index) { index += 1 }
                if index < count { index += 2 }
                emit(.comment, start, index)
                continue
            }

            if character == "\"" || character == "'" || (character == "`" && backtickLanguages.contains(language)) {
                let start = index
                let quote = character
                let triple = language == .python && index + 2 < count && characters[index + 1] == quote && characters[index + 2] == quote
                if triple { index += 3 } else { index += 1 }
                while index < count {
                    if characters[index] == "\\" {
                        index = min(count, index + 2)
                        continue
                    }
                    if triple {
                        if index + 2 < count, characters[index] == quote, characters[index + 1] == quote, characters[index + 2] == quote {
                            index += 3
                            break
                        }
                        index += 1
                        continue
                    }
                    if characters[index] == quote {
                        index += 1
                        break
                    }
                    if characters[index] == "\n" && quote != "`" {
                        break
                    }
                    index += 1
                }
                let kind: TokenKind = (language == .json && nextNonWhitespace(after: index) == ":") ? .key : .string
                emit(kind, start, index)
                continue
            }

            if character.isNumber, !(index > 0 && isIdentifierPart(characters[index - 1])) {
                let start = index
                while index < count {
                    let value = characters[index]
                    if value.isHexDigit || value.isNumber || value == "_" || value == "." {
                        index += 1
                    } else if (value == "+" || value == "-"), index > start, characters[index - 1].lowercased() == "e" {
                        index += 1
                    } else {
                        break
                    }
                }
                emit(.number, start, index)
                continue
            }

            if isIdentifierStart(character) {
                let start = index
                index += 1
                while index < count, isIdentifierPart(characters[index]) { index += 1 }
                let word = String(characters[start..<index])
                let lookup = language == .sql ? word.uppercased() : word
                let kind: TokenKind
                if keywords.contains(lookup) {
                    kind = .keyword
                } else if (language == .yaml || language == .toml), nextNonWhitespace(after: index) == ":" || nextNonWhitespace(after: index) == "=" {
                    kind = .key
                } else if let first = word.first, first.isUppercase, word.count > 1, ![.json, .shell, .yaml, .toml].contains(language) {
                    kind = .typeName
                } else {
                    kind = .plain
                }
                emit(kind, start, index)
                continue
            }

            if "{}[]()<>=+-*/%&|^~!?:;,.@\\".contains(character) {
                emit(.punctuation, index, index + 1)
            } else {
                emit(.plain, index, index + 1)
            }
            index += 1
        }

        var result = AttributedString()
        for token in tokens {
            var piece = AttributedString(token.text)
            piece.foregroundColor = color(for: token.kind, dark: dark)
            result += piece
        }
        if source.count > budget {
            result += AttributedString(String(source.dropFirst(budget)))
        }
        return result
    }

    private static func consumeString(_ characters: [Character], from start: Int, quote: Character, allowNewline: Bool) -> Int {
        var index = start + 1
        while index < characters.count {
            if characters[index] == "\\" {
                index = min(characters.count, index + 2)
                continue
            }
            if characters[index] == quote {
                return index + 1
            }
            if characters[index] == "\n" && !allowNewline { return index }
            index += 1
        }
        return index
    }

    private static func isIdentifierStart(_ character: Character) -> Bool {
        character.isLetter || character == "_" || character == "$"
    }

    private static func isIdentifierPart(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "$"
    }

    private static func color(for kind: TokenKind, dark: Bool) -> Color {
        switch kind {
        case .plain, .punctuation:
            return dark ? Color(red: 0.89, green: 0.92, blue: 0.97) : Color(red: 0.12, green: 0.15, blue: 0.20)
        case .keyword:
            return dark ? Color(red: 1.0, green: 0.43, blue: 0.66) : Color(red: 0.68, green: 0.10, blue: 0.45)
        case .typeName:
            return dark ? Color(red: 0.40, green: 0.80, blue: 0.95) : Color(red: 0.04, green: 0.44, blue: 0.60)
        case .string:
            return dark ? Color(red: 0.98, green: 0.60, blue: 0.38) : Color(red: 0.72, green: 0.23, blue: 0.08)
        case .key:
            return dark ? Color(red: 0.46, green: 0.76, blue: 1.0) : Color(red: 0.0, green: 0.34, blue: 0.72)
        case .number:
            return dark ? Color(red: 0.96, green: 0.80, blue: 0.40) : Color(red: 0.55, green: 0.34, blue: 0.02)
        case .comment:
            return dark ? Color(red: 0.47, green: 0.64, blue: 0.53) : Color(red: 0.32, green: 0.48, blue: 0.38)
        case .attribute:
            return dark ? Color(red: 0.95, green: 0.78, blue: 0.42) : Color(red: 0.61, green: 0.36, blue: 0.04)
        }
    }

    private static func keywordSet(for language: CodeLanguage) -> Set<String> {
        switch language {
        case .swift:
            return ["actor", "any", "as", "associatedtype", "async", "await", "borrowing", "break", "case", "catch", "class", "consuming", "continue", "convenience", "defer", "deinit", "do", "dynamic", "else", "enum", "extension", "fallthrough", "false", "fileprivate", "final", "for", "func", "get", "guard", "if", "import", "in", "indirect", "infix", "init", "inout", "internal", "is", "isolated", "lazy", "let", "mutating", "nil", "nonisolated", "nonmutating", "open", "operator", "override", "package", "postfix", "prefix", "private", "protocol", "public", "repeat", "required", "rethrows", "return", "self", "Self", "set", "some", "static", "struct", "subscript", "super", "switch", "throw", "throws", "true", "try", "typealias", "unowned", "var", "weak", "where", "while"]
        case .javascript, .typescript:
            var words: Set<String> = ["as", "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do", "else", "enum", "export", "extends", "false", "finally", "for", "from", "function", "get", "if", "implements", "import", "in", "instanceof", "interface", "let", "namespace", "new", "null", "of", "private", "protected", "public", "readonly", "return", "set", "static", "super", "switch", "this", "throw", "true", "try", "type", "typeof", "undefined", "var", "void", "while", "with", "yield", "declare", "abstract", "any", "keyof", "satisfies"]
            if language == .typescript { words.formUnion(["number", "string", "boolean", "unknown", "never", "infer", "is", "asserts"]) }
            return words
        case .python:
            return ["False", "None", "True", "and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "try", "while", "with", "yield", "match", "case"]
        case .ruby:
            return ["BEGIN", "END", "alias", "and", "begin", "break", "case", "class", "def", "defined?", "do", "else", "elsif", "end", "ensure", "false", "for", "if", "in", "module", "next", "nil", "not", "or", "redo", "rescue", "retry", "return", "self", "super", "then", "true", "undef", "unless", "until", "when", "while", "yield", "require", "require_relative"]
        case .php:
            return ["abstract", "and", "array", "as", "break", "callable", "case", "catch", "class", "clone", "const", "continue", "declare", "default", "do", "echo", "else", "elseif", "empty", "enddeclare", "endfor", "endforeach", "endif", "endswitch", "endwhile", "enum", "extends", "final", "finally", "fn", "for", "foreach", "function", "global", "if", "implements", "include", "instanceof", "interface", "isset", "list", "match", "namespace", "new", "null", "or", "print", "private", "protected", "public", "readonly", "require", "return", "static", "switch", "throw", "trait", "true", "false", "try", "unset", "use", "var", "while", "xor", "yield"]
        case .java, .kotlin:
            return ["abstract", "actual", "annotation", "as", "boolean", "break", "byte", "case", "catch", "char", "class", "companion", "const", "constructor", "continue", "data", "default", "do", "double", "else", "enum", "expect", "extends", "external", "false", "final", "finally", "float", "for", "fun", "goto", "if", "implements", "import", "in", "infix", "inline", "instanceof", "int", "interface", "internal", "is", "lateinit", "long", "native", "new", "null", "object", "open", "operator", "out", "override", "package", "private", "protected", "public", "reified", "return", "sealed", "short", "static", "strictfp", "super", "suspend", "switch", "synchronized", "tailrec", "this", "throw", "throws", "transient", "true", "try", "typealias", "val", "var", "vararg", "void", "volatile", "when", "while"]
        case .c, .cpp:
            return ["auto", "bool", "break", "case", "catch", "char", "class", "const", "constexpr", "continue", "default", "delete", "do", "double", "else", "enum", "explicit", "export", "extern", "false", "float", "for", "friend", "goto", "if", "inline", "int", "long", "namespace", "new", "noexcept", "nullptr", "operator", "private", "protected", "public", "register", "return", "short", "signed", "sizeof", "static", "struct", "switch", "template", "this", "throw", "true", "try", "typedef", "typename", "union", "unsigned", "using", "virtual", "void", "volatile", "while", "#include", "#define"]
        case .csharp:
            return ["abstract", "as", "async", "await", "base", "bool", "break", "byte", "case", "catch", "char", "checked", "class", "const", "continue", "decimal", "default", "delegate", "do", "double", "else", "enum", "event", "explicit", "extern", "false", "finally", "fixed", "float", "for", "foreach", "get", "goto", "if", "implicit", "in", "int", "interface", "internal", "is", "lock", "long", "namespace", "new", "null", "object", "operator", "out", "override", "params", "private", "protected", "public", "readonly", "record", "ref", "return", "sbyte", "sealed", "set", "short", "sizeof", "stackalloc", "static", "string", "struct", "switch", "this", "throw", "true", "try", "typeof", "uint", "ulong", "unchecked", "unsafe", "ushort", "using", "var", "virtual", "void", "volatile", "while", "with", "yield"]
        case .go:
            return ["break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "false", "for", "func", "go", "goto", "if", "import", "interface", "map", "nil", "package", "range", "return", "select", "struct", "switch", "true", "type", "var"]
        case .rust:
            return ["as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self", "Self", "static", "struct", "super", "trait", "true", "type", "unsafe", "use", "where", "while", "yield"]
        case .shell:
            return ["alias", "break", "case", "cd", "continue", "declare", "do", "done", "echo", "elif", "else", "esac", "exit", "export", "fi", "for", "function", "if", "in", "local", "readonly", "return", "select", "set", "shift", "source", "then", "time", "trap", "typeset", "unset", "until", "while"]
        case .sql:
            return ["ADD", "ALL", "ALTER", "AND", "ANY", "AS", "ASC", "BETWEEN", "BY", "CASE", "CHECK", "COLUMN", "COMMIT", "CONSTRAINT", "CREATE", "CROSS", "DATABASE", "DEFAULT", "DELETE", "DESC", "DISTINCT", "DROP", "ELSE", "END", "EXCEPT", "EXISTS", "FALSE", "FETCH", "FOREIGN", "FROM", "FULL", "GROUP", "HAVING", "IN", "INDEX", "INNER", "INSERT", "INTERSECT", "INTO", "IS", "JOIN", "KEY", "LEFT", "LIKE", "LIMIT", "NOT", "NULL", "OFFSET", "ON", "OR", "ORDER", "OUTER", "PRIMARY", "REFERENCES", "REPLACE", "RIGHT", "ROLLBACK", "SELECT", "SET", "TABLE", "THEN", "TRUE", "UNION", "UNIQUE", "UPDATE", "USING", "VALUES", "VIEW", "WHEN", "WHERE", "WITH"]
        case .json:
            return ["true", "false", "null"]
        case .yaml, .toml:
            return ["true", "false", "null", "yes", "no", "on", "off"]
        case .css:
            return ["@media", "@import", "@keyframes", "@supports", "!important", "and", "not", "only", "from", "to"]
        case .html, .markup, .plain:
            return []
        }
    }
}
