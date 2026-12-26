import CoreText
import Foundation
import UniformTypeIdentifiers

public enum PreviewPayload: Sendable {
    case image(URL)
    case markdown(MarkdownPreview)
    case code(CodePreview)
    case table(TablePreview)
    case geoJSON(GeoJSONPreview)
    case pdf(URL)
    case video(URL)
    case audio(URL)
    case font(FontFaceCatalog)
    case quickLook(URL)
    case unsupported(String)

    public var isUnsupported: Bool {
        if case .unsupported = self { return true }
        return false
    }

    public var needsSystemQuickLook: Bool {
        if case .quickLook = self { return true }
        return false
    }

    public var supportsHoverPreview: Bool {
        switch self {
        case .unsupported, .video, .audio: return false
        default: return true
        }
    }
}

public struct FontFaceCatalog: Sendable {
    public let faces: [FontFacePreview]

    public init(faces: [FontFacePreview]) {
        self.faces = faces
    }
}

public struct FontFacePreview: Sendable, Identifiable {
    public let id: Int
    public let postScriptName: String
    public let displayName: String
    public let familyName: String

    public init(id: Int, postScriptName: String, displayName: String, familyName: String) {
        self.id = id
        self.postScriptName = postScriptName
        self.displayName = displayName
        self.familyName = familyName
    }
}

public struct CodePreview: Sendable {
    public let text: String
    public let language: CodeLanguage
    public let lineCount: Int
    public let truncated: Bool

    public init(text: String, language: CodeLanguage, lineCount: Int? = nil, truncated: Bool = false) {
        self.text = text
        self.language = language
        self.lineCount = lineCount ?? max(1, text.reduce(into: 1) { count, character in
            if character == "\n" { count += 1 }
        } - (text.hasSuffix("\n") ? 1 : 0))
        self.truncated = truncated
    }
}

public enum CodeLanguage: String, Sendable {
    case plain, swift, javascript, typescript, python, ruby, php, java, kotlin
    case c, cpp, csharp, go, rust, shell, sql, json, yaml, toml, markup, html, css

    public var displayName: String {
        switch self {
        case .plain: return "纯文本"
        case .swift: return "Swift"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .python: return "Python"
        case .ruby: return "Ruby"
        case .php: return "PHP"
        case .java: return "Java"
        case .kotlin: return "Kotlin"
        case .c: return "C"
        case .cpp: return "C++"
        case .csharp: return "C#"
        case .go: return "Go"
        case .rust: return "Rust"
        case .shell: return "Shell"
        case .sql: return "SQL"
        case .json: return "JSON"
        case .yaml: return "YAML"
        case .toml: return "TOML"
        case .markup: return "XML / Plist"
        case .html: return "HTML"
        case .css: return "CSS"
        }
    }

    public init(fileExtension: String, fileName: String) {
        let ext = fileExtension.lowercased()
        let lowerName = fileName.lowercased()
        if lowerName == "dockerfile" || lowerName.hasPrefix("dockerfile.") { self = .shell; return }
        if lowerName == "makefile" || lowerName.hasPrefix("makefile.") { self = .shell; return }
        switch ext {
        case "swift": self = .swift
        case "js", "jsx", "mjs", "cjs": self = .javascript
        case "ts", "tsx", "mts", "cts": self = .typescript
        case "py", "pyw", "pyi": self = .python
        case "rb", "rake", "gemspec": self = .ruby
        case "php", "phtml": self = .php
        case "java": self = .java
        case "kt", "kts": self = .kotlin
        case "c", "h", "m", "mm": self = .c
        case "cpp", "cc", "cxx", "hpp", "hh", "hxx": self = .cpp
        case "cs": self = .csharp
        case "go": self = .go
        case "rs": self = .rust
        case "sh", "zsh", "bash", "fish", "command": self = .shell
        case "sql": self = .sql
        case "json", "jsonc", "json5", "jsonl", "ndjson", "ipynb": self = .json
        case "yaml", "yml": self = .yaml
        case "toml": self = .toml
        case "xml", "plist", "xib", "storyboard", "svg", "xcconfig", "entitlements": self = .markup
        case "html", "htm", "xhtml", "vue", "svelte": self = .html
        case "css", "scss", "sass", "less": self = .css
        default: self = .plain
        }
    }
}

public enum PreviewInspector {
    public static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "bmp", "tif", "tiff", "heic", "heif", "webp", "svg", "ico", "avif", "jfif"
    ]
    public static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn"]
    public static let tableExtensions: Set<String> = ["csv", "tsv", "tab"]
    public static let geoJSONExtensions: Set<String> = ["geojson", "geojsonl", "geojsonseq", "ndgeojson"]
    public static let pdfExtensions: Set<String> = ["pdf"]
    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mpeg", "mpg", "3gp", "3g2", "ts", "mts", "m2ts"
    ]
    public static let audioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "wav", "wave", "aif", "aiff", "aifc", "flac", "aac", "ogg", "oga", "opus", "caf", "ape"
    ]
    public static let textExtensions: Set<String> = [
        "txt", "text", "log", "csv", "tsv", "md", "markdown", "json", "jsonc", "json5", "jsonl", "ndjson", "geojson",
        "xml", "plist", "xib", "storyboard", "entitlements", "xcconfig", "yml", "yaml", "toml",
        "html", "htm", "xhtml", "vue", "svelte", "css", "scss", "sass", "less",
        "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts", "swift", "py", "pyw", "pyi", "rb", "rake", "gemspec",
        "go", "rs", "java", "kt", "kts", "c", "h", "m", "mm", "cpp", "cc", "cxx", "hpp", "hh", "hxx", "cs", "php",
        "sh", "zsh", "bash", "fish", "command", "sql", "ini", "cfg", "conf", "properties", "env", "gitignore",
        "dockerignore", "editorconfig", "dockerfile", "makefile", "cmake", "gradle", "sbt", "tf", "hcl", "tex", "diff", "patch"
    ]
    public static let fontExtensions: Set<String> = ["ttf", "otf", "ttc", "otc", "dfont"]
    public static let quickLookExtensions: Set<String> = [
        "doc", "docx", "docm", "dot", "dotx", "xls", "xlsx", "xlsm", "ppt", "pptx", "pptm",
        "pages", "numbers", "key", "rtf", "rtfd", "odt", "ods", "odp", "epub",
        "avi", "mkv", "webm", "ogv"
    ]

    private static let textLimit = 512 * 1024
    private static let codeLimit = 40 * 1024
    private static let geoJSONLimit = 8 * 1024 * 1024

    public static func inspect(fileURL: URL, name: String) -> PreviewPayload {
        let lowerName = name.lowercased()
        let ext = (name as NSString).pathExtension.lowercased()
        let isReadme = ["readme", "license", "licence", "changelog", "authors", "notice", "copying"].contains { lowerName == $0 || lowerName.hasPrefix($0 + ".") }

        if imageExtensions.contains(ext) { return .image(fileURL) }
        if pdfExtensions.contains(ext) { return .pdf(fileURL) }
        if videoExtensions.contains(ext) { return .video(fileURL) }
        if audioExtensions.contains(ext) { return .audio(fileURL) }
        if fontExtensions.contains(ext) { return inspectFont(fileURL: fileURL) }
        if geoJSONExtensions.contains(ext) || lowerName.hasSuffix(".geo.json") { return inspectGeoJSON(fileURL: fileURL, name: name) }
        if markdownExtensions.contains(ext) { return inspectMarkdown(fileURL: fileURL, name: name) }
        if tableExtensions.contains(ext) { return inspectTable(fileURL: fileURL, name: name, ext: ext) }

        if textExtensions.contains(ext) || isReadme || ext.isEmpty {
            return inspectText(fileURL: fileURL, name: name, ext: ext)
        }

        if quickLookExtensions.contains(ext) { return .quickLook(fileURL) }

        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .image) { return .image(fileURL) }
            if type.conforms(to: .pdf) { return .pdf(fileURL) }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video(fileURL) }
            if type.conforms(to: .audio) { return .audio(fileURL) }
            if type.conforms(to: .sourceCode) || type.conforms(to: .text) || type.conforms(to: .script) {
                return inspectText(fileURL: fileURL, name: name, ext: ext)
            }
            if type.conforms(to: .spreadsheet) || type.conforms(to: .presentation) || type.conforms(to: .rtf) {
                return .quickLook(fileURL)
            }
        }
        return .unsupported("这种文件暂不支持在窗口内预览，可以解压后用系统应用打开。")
    }

    private static func inspectFont(fileURL: URL) -> PreviewPayload {
        guard let rawDescriptors = CTFontManagerCreateFontDescriptorsFromURL(fileURL as CFURL) as? [CTFontDescriptor], !rawDescriptors.isEmpty else {
            return .unsupported("无法读取这个字体文件，它可能已损坏，或者不是系统支持的 TrueType / OpenType 字体。")
        }
        // Make an uninstalled archive font drawable in this process only. This
        // does not install it for the user; explicit installation stays a Flow action.
        var registrationError: Unmanaged<CFError>?
        _ = CTFontManagerRegisterFontsForURL(fileURL as CFURL, .process, &registrationError)
        let faces: [FontFacePreview] = rawDescriptors.prefix(16).enumerated().map { index, descriptor in
            let font = CTFontCreateWithFontDescriptor(descriptor, 32, nil)
            let postScript = CTFontCopyPostScriptName(font) as String
            let full = CTFontCopyFullName(font) as String
            let family = CTFontCopyFamilyName(font) as String
            return FontFacePreview(
                id: index,
                postScriptName: postScript,
                displayName: full.isEmpty ? postScript : full,
                familyName: family.isEmpty ? postScript : family
            )
        }
        return faces.isEmpty ? .unsupported("这个字体文件里没有可显示的字体样式。") : .font(FontFaceCatalog(faces: faces))
    }

    // MARK: - Text

    private static func inspectMarkdown(fileURL: URL, name: String) -> PreviewPayload {
        guard let data = readData(fileURL, limit: textLimit, name: name, binaryFallback: false) else {
            return .unsupported("无法读取这个 Markdown 文件。")
        }
        let decoded = decodeText(data.data, truncated: data.truncated)
        guard let text = decoded.text else {
            return .unsupported("这个 Markdown 文件使用了暂不支持的文字编码。")
        }
        return .markdown(MarkdownPreview(source: text, truncated: decoded.truncated))
    }

    private static func inspectText(fileURL: URL, name: String, ext: String) -> PreviewPayload {
        let language = CodeLanguage(fileExtension: ext, fileName: name)
        let limit = language == .plain ? textLimit : codeLimit
        guard let data = readData(fileURL, limit: limit, name: name, binaryFallback: true) else {
            return .unsupported("无法读取这个文本文件。")
        }
        let decoded = decodeText(data.data, truncated: data.truncated)
        guard let text = decoded.text else {
            return .unsupported("这个文件看起来是二进制内容，暂不能作为文本预览。")
        }
        if language == .json {
            return .code(makeJSONPreview(text: text, truncated: decoded.truncated))
        }
        return .code(CodePreview(text: text, language: language, truncated: decoded.truncated))
    }

    private static func makeJSONPreview(text: String, truncated: Bool) -> CodePreview {
        guard !truncated, let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return CodePreview(text: text, language: .json, truncated: truncated)
        }
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let pretty = try? JSONSerialization.data(withJSONObject: object, options: options),
           let output = String(data: pretty, encoding: .utf8),
           output.utf8.count <= codeLimit {
            return CodePreview(text: output, language: .json, truncated: false)
        }
        return CodePreview(text: text, language: .json, truncated: truncated)
    }

    private static func inspectGeoJSON(fileURL: URL, name: String) -> PreviewPayload {
        guard let data = readData(fileURL, limit: geoJSONLimit, name: name, binaryFallback: false) else {
            return .unsupported("无法读取这个 GeoJSON 文件。")
        }
        guard !data.truncated, var text = decodeText(data.data, truncated: false).text else {
            if let preview = readTextPreview(fileURL: fileURL) {
                return .code(CodePreview(text: preview.text, language: .json, truncated: preview.truncated))
            }
            return .unsupported("这个 GeoJSON 文件较大，无法完整解析。可以解压后用系统应用打开。")
        }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        do {
            let parsed = try GeoJSONParser.parse(text: text)
            if let parsed { return .geoJSON(parsed) }
        } catch {
            // A malformed or experimental file still deserves a readable fallback.
            if let preview = readTextPreview(fileURL: fileURL) {
                return .code(CodePreview(text: preview.text, language: .json, truncated: preview.truncated))
            }
            return .unsupported("这个 GeoJSON 无法解析：\(error.localizedDescription)")
        }
        if let preview = readTextPreview(fileURL: fileURL) {
            return .code(CodePreview(text: preview.text, language: .json, truncated: preview.truncated))
        }
        return .unsupported("这个文件里没有可显示的 GeoJSON 内容。")
    }

    private static func readTextPreview(fileURL: URL) -> (text: String, truncated: Bool)? {
        guard let data = readData(fileURL, limit: codeLimit, name: fileURL.lastPathComponent, binaryFallback: true) else { return nil }
        return decodeText(data.data, truncated: data.truncated).text.map { ($0, data.truncated) }
    }

    private static func inspectTable(fileURL: URL, name: String, ext: String) -> PreviewPayload {
        guard let data = readData(fileURL, limit: 6 * 1024 * 1024, name: name, binaryFallback: true) else {
            return .unsupported("无法读取这个表格文件。")
        }
        let decoded = decodeText(data.data, truncated: data.truncated)
        guard let text = decoded.text else {
            return .unsupported("这个表格使用了暂不支持的文字编码。")
        }
        let preferred: Character? = ext == "csv" ? nil : "\t"
        let table = CSVTableParser.parse(text: text, preferredDelimiter: preferred, maximumRows: 500)
        return .table(table)
    }

    // MARK: - Bytes

    private struct RawRead {
        let data: Data
        let truncated: Bool
    }

    private static func readData(_ url: URL, limit: Int, name: String, binaryFallback: Bool) -> RawRead? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1) else { return nil }
        if data.count > limit {
            return RawRead(data: data.prefix(limit), truncated: true)
        }
        return RawRead(data: data, truncated: false)
    }

    private static func decodedUTF8(_ data: Data, allowTruncatedTail: Bool) -> String? {
        func valid(_ candidate: Data) -> String? {
            guard let text = String(data: candidate, encoding: .utf8),
                  !text.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
            return text
        }
        if let text = valid(data) { return text }
        guard allowTruncatedTail else { return nil }
        // The byte budget may split a multi-byte UTF-8 scalar at the boundary.
        for dropped in 1...3 where data.count > dropped {
            if let text = valid(Data(data.dropLast(dropped))) { return text }
        }
        return nil
    }

    private static func decodeText(_ data: Data, truncated: Bool) -> (text: String?, truncated: Bool) {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            return (decodedUTF8(Data(data.dropFirst(3)), allowTruncatedTail: truncated), truncated)
        }
        if bytes.starts(with: [0xFF, 0xFE, 0x00, 0x00]) {
            return (String(data: data.dropFirst(4), encoding: .utf32LittleEndian), truncated)
        }
        if bytes.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            return (String(data: data.dropFirst(4), encoding: .utf32BigEndian), truncated)
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            return (String(data: data.dropFirst(2), encoding: .utf16LittleEndian), truncated)
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            return (String(data: data.dropFirst(2), encoding: .utf16BigEndian), truncated)
        }
        if let utf8 = decodedUTF8(data, allowTruncatedTail: truncated) {
            return (utf8, truncated)
        }
        // UTF-16 without a byte-order mark is common on older Windows systems.
        let sample = [UInt8](data.prefix(256))
        if sample.count >= 4 {
            let evenZeros = stride(from: 0, to: sample.count - 1, by: 2).filter { sample[$0] == 0 }.count
            let oddZeros = stride(from: 1, to: sample.count, by: 2).filter { sample[$0] == 0 }.count
            if oddZeros > sample.count / 6 && evenZeros == 0, let text = String(data: data, encoding: .utf16LittleEndian) {
                return (text, truncated)
            }
            if evenZeros > sample.count / 6 && oddZeros == 0, let text = String(data: data, encoding: .utf16BigEndian) {
                return (text, truncated)
            }
        }
        // GB 18030 covers GBK/GB2312 text often found in Chinese archives.
        let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let gb = String(data: data, encoding: gbEncoding), !gb.unicodeScalars.contains(where: { $0.value == 0 }) {
            return (gb, truncated)
        }
        if data.prefix(4096).contains(0) { return (nil, truncated) }
        if let latin = String(data: data, encoding: .isoLatin1) { return (latin, truncated) }
        return (nil, truncated)
    }
}
