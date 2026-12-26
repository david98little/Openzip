import AppKit
import Foundation
import XCTest
@testable import ArchiveCore

final class RichPreviewTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDownWithError() throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories.removeAll()
        try super.tearDownWithError()
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenzipRichTests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryDirectories.append(url)
        return url
    }

    func testMarkdownParserCoversRichBlocks() throws {
        let source = """
        # 示例项目资料

        > 一份用于验证 **Markdown** 排版的样本。

        ## 数据概览

        | 编号 | 类型 | 面积 |
        | :--- | :---: | ---: |
        | 01 | 公园绿地 | 12.40 ha |
        | 02 | 防护绿地 | 3.80 ha |

        - [x] 标题与列表
        - [ ] 待办事项

        1. 第一项
        2. 第二项

        ```swift
        let greeting = "Openzip"
        print(greeting)
        ```

        ---

        最后一段包含 `inline code` 和 [链接](https://example.com)。
        """
        let document = MarkdownParser.parse(source)
        var headings: [(Int, String)] = []
        var tables: [MarkdownTable] = []
        var lists: [[MarkdownListItem]] = []
        var codeBlocks: [(String?, String)] = []
        var quotes: [String] = []
        var rules = 0
        for block in document.blocks {
            switch block {
            case .heading(let level, let text): headings.append((level, text))
            case .table(let table): tables.append(table)
            case .list(let items): lists.append(items)
            case .code(let language, let text): codeBlocks.append((language, text))
            case .quote(let text): quotes.append(text)
            case .rule: rules += 1
            case .paragraph: break
            }
        }
        XCTAssertEqual(headings.map(\.0), [1, 2])
        XCTAssertEqual(headings.map(\.1), ["示例项目资料", "数据概览"])
        XCTAssertEqual(quotes.count, 1)
        XCTAssertTrue(quotes[0].contains("Markdown"))
        XCTAssertEqual(tables.count, 1)
        XCTAssertEqual(tables[0].headers, ["编号", "类型", "面积"])
        XCTAssertEqual(tables[0].rows, [["01", "公园绿地", "12.40 ha"], ["02", "防护绿地", "3.80 ha"]])
        XCTAssertEqual(tables[0].alignments.count, 3)
        if case .center = tables[0].alignments[1] {} else { XCTFail("Expected centered column") }
        if case .trailing = tables[0].alignments[2] {} else { XCTFail("Expected trailing column") }
        XCTAssertEqual(codeBlocks.first?.0, "swift")
        XCTAssertTrue(codeBlocks.first?.1.contains("print(greeting)") == true)
        XCTAssertEqual(codeBlocks.first?.1.components(separatedBy: "\n").count, 2)
        XCTAssertEqual(rules, 1)
        let allItems = lists.flatMap { $0 }
        XCTAssertTrue(allItems.contains(where: { $0.checked == true && $0.text.contains("标题") }))
        XCTAssertTrue(allItems.contains(where: { $0.checked == false && $0.text.contains("待办") }))
        XCTAssertTrue(allItems.contains(where: { $0.order == 2 && $0.text.contains("第二项") }))
        XCTAssertTrue(document.blocks.contains { block in
            if case .paragraph(let text) = block { return text.contains("inline code") && text.contains("[链接]") }
            return false
        })
    }

    func testGeoJSONParserReadsFeatureCollectionGeometryAndProperties() throws {
        let json = """
        {"type":"FeatureCollection","name":"合成样本","features":[
          {"type":"Feature","properties":{"name":"区域 A","类别":"多边形","面积":12.4,"tags":["示例","测试"]},"geometry":{"type":"Polygon","coordinates":[[[12.10,48.10],[12.20,48.10],[12.20,48.15],[12.10,48.15],[12.10,48.10]],[[12.13,48.12],[12.15,48.12],[12.15,48.13],[12.13,48.12]]]}},
          {"type":"Feature","properties":{"name":"路径 B","类别":"折线"},"geometry":{"type":"LineString","coordinates":[[12.12,48.105],[12.18,48.12],[12.22,48.145]]}},
          {"type":"Feature","properties":{"name":"标记 C"},"geometry":{"type":"Point","coordinates":[12.14,48.13]}},
          {"type":"Feature","properties":{"name":"无几何"},"geometry":null}
        ]}
        """
        let preview = try XCTUnwrap(try GeoJSONParser.parse(text: json))
        XCTAssertEqual(preview.featureCount, 4)
        XCTAssertEqual(preview.features[0].title, "区域 A")
        XCTAssertEqual(preview.features[0].kind, "Polygon · 面")
        XCTAssertEqual(preview.features[0].coordinateCount, 9)
        XCTAssertTrue(preview.features[0].properties.contains(where: { $0.key == "tags" && $0.value.contains("示例") }))
        XCTAssertEqual(preview.features[1].kind, "LineString · 线")
        XCTAssertEqual(preview.features[2].kind, "Point · 点")
        XCTAssertEqual(preview.features[3].coordinateCount, 0)
        XCTAssertNil(preview.features[3].geometry)
        let bounds = try XCTUnwrap(preview.bounds)
        XCTAssertEqual(bounds.minLongitude, 12.10, accuracy: 0.0001)
        XCTAssertEqual(bounds.maxLongitude, 12.22, accuracy: 0.0001)
        XCTAssertEqual(bounds.minLatitude, 48.10, accuracy: 0.0001)
        XCTAssertEqual(bounds.maxLatitude, 48.15, accuracy: 0.0001)
        XCTAssertEqual(preview.typeCounts.first(where: { $0.kind == "Polygon" })?.count, 1)
        XCTAssertEqual(preview.crs, "WGS 84")
        XCTAssertFalse(preview.warnings.isEmpty)
    }

    func testGeoJSONSupportsNewlineDelimitedFeaturesAndGeometryCollections() throws {
        let lines = """
        {"type":"Feature","properties":{"name":"一"},"geometry":{"type":"Point","coordinates":[12.6,48.9]}}
        {"type":"Feature","properties":{"name":"二"},"geometry":{"type":"GeometryCollection","geometries":[{"type":"Point","coordinates":[12.7,49.0]},{"type":"LineString","coordinates":[[12.7,49.0],[12.8,49.1]]}]}}
        """
        let preview = try XCTUnwrap(try GeoJSONParser.parse(text: lines))
        XCTAssertEqual(preview.featureCount, 2)
        XCTAssertEqual(preview.features.map(\.id), [0, 1], "Each sequence feature needs a stable unique identity")
        XCTAssertEqual(preview.features[1].kind, "GeometryCollection · 几何集合")
        XCTAssertEqual(preview.features[1].coordinateCount, 3)
        XCTAssertNotNil(preview.bounds)
        XCTAssertTrue(preview.warnings.contains(where: { $0.contains("按行读取") }))
        XCTAssertNil(try GeoJSONParser.parse(text: "{\"hello\":\"world\"}"))

        let textSequence = "\u{1E}{\n  \"type\": \"Feature\",\n  \"properties\": {\"name\": \"序列一\"},\n  \"geometry\": {\"type\": \"Point\", \"coordinates\": [12.6, 48.9]}\n}\n\u{1E}{\"type\":\"Feature\",\"properties\":{\"name\":\"序列二\"},\"geometry\":{\"type\":\"Point\",\"coordinates\":[12.7, 49.0]}}\n"
        let sequence = try XCTUnwrap(try GeoJSONParser.parse(text: textSequence))
        XCTAssertEqual(sequence.featureCount, 2)
        XCTAssertEqual(sequence.features.map(\.id), [0, 1])
        XCTAssertEqual(sequence.features.map(\.title), ["序列一", "序列二"])
        XCTAssertTrue(sequence.warnings.contains(where: { $0.contains("文本序列") }))

        let untitledLines = """
        {"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[12.6,48.9]}}
        {"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[12.7,49.0]}}
        """
        let untitled = try XCTUnwrap(try GeoJSONParser.parse(text: untitledLines))
        XCTAssertEqual(untitled.features.map(\.id), [0, 1])
        XCTAssertEqual(untitled.features.map(\.title), ["要素 1", "要素 2"])
    }

    func testCSVTableHandlesQuotesNewlinesAndTruncation() {
        let csv = "名称,面积,备注\r\n\"公园, 一期\",12.4,\"第一行\n第二行 \"\"引用\"\"\"\r\n防护北段,3.8,plain\r\n"
        let table = CSVTableParser.parse(text: csv)
        XCTAssertEqual(table.headers, ["名称", "面积", "备注"])
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertEqual(table.rows[0][0], "公园, 一期")
        XCTAssertEqual(table.rows[0][2], "第一行\n第二行 \"引用\"")
        XCTAssertEqual(table.rows[1], ["防护北段", "3.8", "plain"])
        XCTAssertEqual(table.delimiterLabel, "逗号分隔")
        XCTAssertFalse(table.truncated)

        let limited = CSVTableParser.parse(text: csv, maximumRows: 1)
        XCTAssertEqual(limited.rows.count, 1)
        XCTAssertEqual(limited.totalRows, 2)
        XCTAssertTrue(limited.truncated)

        let tsv = CSVTableParser.parse(text: "a\tb\n1\t2\n", preferredDelimiter: "\t")
        XCTAssertEqual(tsv.headers, ["a", "b"])
        XCTAssertEqual(tsv.rows, [["1", "2"]])
        XCTAssertEqual(tsv.delimiterLabel, "制表符分隔")

        let quotedEmpty = CSVTableParser.parse(text: "value\n\"\"\n\"x\"\n\n\"\"\n")
        XCTAssertEqual(quotedEmpty.totalRows, 3)
        XCTAssertEqual(quotedEmpty.rows, [[""], ["x"], [""]])
        XCTAssertFalse(quotedEmpty.truncated)

        let wideHeader = (0..<100).map { "C\($0)" }.joined(separator: ",")
        let wideRow = Array(repeating: "1", count: 100).joined(separator: ",")
        let wide = CSVTableParser.parse(text: wideHeader + "\n" + wideRow, maximumRows: 5, maximumColumns: 10)
        XCTAssertEqual(wide.columnCount, 10)
        XCTAssertEqual(wide.headers.first, "C0")
        XCTAssertEqual(wide.headers.last, "C9")
        XCTAssertEqual(wide.rows.first?.count, 10)
        XCTAssertTrue(wide.truncated)

        let manyRows = "n\n" + (1...650).map(String.init).joined(separator: "\n") + "\n"
        let tall = CSVTableParser.parse(text: manyRows, maximumRows: 500)
        XCTAssertEqual(tall.totalRows, 650)
        XCTAssertEqual(tall.rows.count, 500)
        XCTAssertEqual(tall.rows.last, ["500"])
        XCTAssertTrue(tall.truncated)
    }

    func testPreviewInspectorRecognisesMarkdownGeoJSONTablesCodeAndAudio() throws {
        let root = try makeTemporaryDirectory()

        let markdownURL = root.appendingPathComponent("说明.md")
        try "# 标题\n\n正文 **加粗**".write(to: markdownURL, atomically: true, encoding: .utf8)
        guard case .markdown(let markdown) = PreviewInspector.inspect(fileURL: markdownURL, name: markdownURL.lastPathComponent) else {
            return XCTFail("Markdown should produce a rich markdown payload")
        }
        XCTAssertTrue(markdown.source.contains("正文"))
        XCTAssertFalse(markdown.truncated)

        let geoURL = root.appendingPathComponent("地块.geojson")
        try "{\"type\":\"Point\",\"coordinates\":[12.14,48.13]}".write(to: geoURL, atomically: true, encoding: .utf8)
        guard case .geoJSON(let geo) = PreviewInspector.inspect(fileURL: geoURL, name: geoURL.lastPathComponent) else {
            return XCTFail("GeoJSON should produce a map payload")
        }
        XCTAssertEqual(geo.featureCount, 1)
        XCTAssertEqual(geo.bounds?.minLongitude, 12.14)

        let invalidGeoURL = root.appendingPathComponent("坏.geojson")
        try "{\"type\":\"FeatureCollection\", broken".write(to: invalidGeoURL, atomically: true, encoding: .utf8)
        guard case .code(let fallback) = PreviewInspector.inspect(fileURL: invalidGeoURL, name: invalidGeoURL.lastPathComponent) else {
            return XCTFail("Malformed GeoJSON should remain readable as highlighted code")
        }
        XCTAssertEqual(fallback.language, .json)
        XCTAssertTrue(fallback.text.contains("FeatureCollection"))

        let csvURL = root.appendingPathComponent("指标.csv")
        try "名称,数值\n绿化率,38.5%\n".write(to: csvURL, atomically: true, encoding: .utf8)
        guard case .table(let table) = PreviewInspector.inspect(fileURL: csvURL, name: csvURL.lastPathComponent) else {
            return XCTFail("CSV should produce a table payload")
        }
        XCTAssertEqual(table.headers, ["名称", "数值"])
        XCTAssertEqual(table.rows, [["绿化率", "38.5%"]])

        let swiftURL = root.appendingPathComponent("示例.swift")
        try "let answer = 42\nprint(answer)\n".write(to: swiftURL, atomically: true, encoding: .utf8)
        guard case .code(let code) = PreviewInspector.inspect(fileURL: swiftURL, name: swiftURL.lastPathComponent) else {
            return XCTFail("Source code should produce a highlighted payload")
        }
        XCTAssertEqual(code.language, .swift)
        XCTAssertEqual(code.lineCount, 2)

        let jsonURL = root.appendingPathComponent("package.json")
        try "{\"name\":\"openzip\",\"private\":true}".write(to: jsonURL, atomically: true, encoding: .utf8)
        guard case .code(let json) = PreviewInspector.inspect(fileURL: jsonURL, name: jsonURL.lastPathComponent) else {
            return XCTFail("JSON should produce a highlighted payload")
        }
        XCTAssertEqual(json.language, .json)
        XCTAssertTrue(json.text.contains("\n"))
        XCTAssertTrue(json.text.contains("\"openzip\""))

        let audioURL = root.appendingPathComponent("提示音.m4a")
        try Data([0, 1, 2, 3]).write(to: audioURL)
        guard case .audio = PreviewInspector.inspect(fileURL: audioURL, name: audioURL.lastPathComponent) else {
            return XCTFail("Common audio extensions should use the audio previewer")
        }

        let nativeVideoURL = root.appendingPathComponent("短片.mp4")
        try Data([0, 1, 2, 3]).write(to: nativeVideoURL)
        guard case .video = PreviewInspector.inspect(fileURL: nativeVideoURL, name: nativeVideoURL.lastPathComponent) else {
            return XCTFail("MP4 should use the AVPlayer previewer")
        }
        for container in ["archive.mkv", "clip.avi", "screen.webm"] {
            let url = root.appendingPathComponent(container)
            try Data([0, 1, 2, 3]).write(to: url)
            guard case .quickLook = PreviewInspector.inspect(fileURL: url, name: container) else {
                return XCTFail("Containers AVFoundation cannot reliably decode should fall back to system Quick Look: \(container)")
            }
        }

        let binaryURL = root.appendingPathComponent("未知.dat")
        try Data([0, 1, 2, 0, 255, 0]).write(to: binaryURL)
        guard case .unsupported = PreviewInspector.inspect(fileURL: binaryURL, name: binaryURL.lastPathComponent) else {
            return XCTFail("Unknown binary files should degrade gracefully")
        }
    }

    func testMarkdownFenceLengthHeadingTextAndBlocksAfterLists() throws {
        let source = """
        ````markdown
        ```swift
        let nested = true
        ```
        ````

        # C#

        ### 标题 ###

        - 列表项
        # 紧跟列表的标题

        - 另一项
        ```js
        console.log("分离代码块")
        ```

        Name | Score
        - | -:
        A | 1

        ```inline code```
        following paragraph
        """
        let document = MarkdownParser.parse(source)
        var headings: [String] = []
        var codes: [(String?, String)] = []
        var lists: [[MarkdownListItem]] = []
        var tables: [MarkdownTable] = []
        var paragraphs: [String] = []
        for block in document.blocks {
            switch block {
            case .heading(_, let text): headings.append(text)
            case .code(let language, let text): codes.append((language, text))
            case .list(let items): lists.append(items)
            case .table(let table): tables.append(table)
            case .paragraph(let text): paragraphs.append(text)
            default: break
            }
        }
        XCTAssertEqual(headings, ["C#", "标题", "紧跟列表的标题"])
        XCTAssertEqual(codes.count, 2)
        XCTAssertEqual(codes[0].0, "markdown")
        XCTAssertTrue(codes[0].1.contains("```swift"))
        XCTAssertTrue(codes[0].1.contains("let nested = true"))
        XCTAssertTrue(codes[0].1.hasSuffix("```"))
        XCTAssertEqual(codes[1].0, "js")
        XCTAssertEqual(codes[1].1, "console.log(\"分离代码块\")")
        XCTAssertEqual(lists.count, 2)
        XCTAssertEqual(lists[0].map(\.text), ["列表项"])
        XCTAssertEqual(lists[1].map(\.text), ["另一项"])
        XCTAssertEqual(tables.count, 1)
        XCTAssertEqual(tables[0].headers, ["Name", "Score"])
        XCTAssertEqual(tables[0].rows, [["A", "1"]])
        XCTAssertEqual(codes.count, 2, "An inline triple-backtick code span must not open a fence")
        XCTAssertTrue(paragraphs.contains(where: { $0.contains("```inline code```") && $0.contains("following paragraph") }))
    }

    func testPreviewInspectorHandlesTruncatedUTF8AndSystemDeclaredTextTypes() throws {
        let root = try makeTemporaryDirectory()
        let prefix = String(repeating: "a", count: 40 * 1024 - 1)
        let largeCode = prefix + "汉字尾部和更多内容"
        let swiftURL = root.appendingPathComponent("长文件.swift")
        try largeCode.write(to: swiftURL, atomically: true, encoding: .utf8)
        guard case .code(let code) = PreviewInspector.inspect(fileURL: swiftURL, name: swiftURL.lastPathComponent) else {
            return XCTFail("A large UTF-8 source file should still be previewed")
        }
        XCTAssertTrue(code.truncated)
        XCTAssertEqual(code.text.count, 40 * 1024 - 1)
        XCTAssertTrue(code.text.allSatisfy { $0 == "a" }, "A split trailing UTF-8 scalar must be dropped, not misdecoded")
        XCTAssertEqual(code.language, .swift)

        let protoURL = root.appendingPathComponent("schema.proto")
        let proto = "syntax = \"proto3\";\nmessage Park { string name = 1; }\n"
        try proto.write(to: protoURL, atomically: true, encoding: .utf8)
        XCTAssertFalse(PreviewInspector.textExtensions.contains("proto"))
        guard case .code(let protoCode) = PreviewInspector.inspect(fileURL: protoURL, name: protoURL.lastPathComponent) else {
            return XCTFail("A system-declared text type outside the explicit list should be shown, not rejected")
        }
        XCTAssertEqual(protoCode.language, .plain)
        XCTAssertTrue(protoCode.text.contains("message Park"))
    }

    func testNestedArchiveUsesIndependentStagingAndRemainsReadable() throws {
        let root = try makeTemporaryDirectory()
        let innerFile = root.appendingPathComponent("内层.txt")
        try "nested payload".write(to: innerFile, atomically: true, encoding: .utf8)
        let innerZip = root.appendingPathComponent("inner.zip")
        try ArchiveService.createArchive(sources: [innerFile], destination: innerZip, format: .zip, level: .balanced)

        let outerSource = root.appendingPathComponent("外层资料", isDirectory: true)
        try FileManager.default.createDirectory(at: outerSource, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: innerZip, to: outerSource.appendingPathComponent("内层.zip"))
        let outerZip = root.appendingPathComponent("outer.zip")
        try ArchiveService.createArchive(sources: [outerSource], destination: outerZip, format: .zip, level: .balanced)

        let outerListing = try ArchiveService.listArchive(at: outerZip)
        let nestedEntry = try XCTUnwrap(outerListing.entries.first(where: { $0.name == "内层.zip" }))
        let artifact = try ArchiveService.prepareNestedArchive(for: nestedEntry, in: outerListing)
        defer { try? FileManager.default.removeItem(at: artifact.directory) }
        XCTAssertTrue(artifact.directory.path.contains("/OpenzipNested/"))
        XCTAssertFalse(artifact.directory.path.contains("/Previews/"), "Nested archives must not live in the clearable preview cache")
        let nestedListing = try ArchiveService.listArchive(at: artifact.fileURL)
        let payload = try XCTUnwrap(nestedListing.entries.first(where: { $0.name == "内层.txt" }))
        let preview = try ArchiveService.preparePreview(for: payload, in: nestedListing)
        defer { try? FileManager.default.removeItem(at: preview.directory) }
        XCTAssertEqual(try String(contentsOf: preview.fileURL, encoding: .utf8), "nested payload")
    }

    func testFontSpecimenPreviewResolvesFacesFromSystemFont() throws {
        let systemFont = URL(fileURLWithPath: "/System/Library/Fonts/Symbol.ttf")
        guard FileManager.default.fileExists(atPath: systemFont.path) else {
            throw XCTSkip("Symbol.ttf is not installed on this machine")
        }
        let catalog: FontFaceCatalog
        if case .font(let value) = PreviewInspector.inspect(fileURL: systemFont, name: "Symbol.ttf") {
            catalog = value
        } else {
            return XCTFail("A valid TrueType font should produce a specimen payload")
        }
        let face = try XCTUnwrap(catalog.faces.first)
        XCTAssertFalse(face.postScriptName.isEmpty)
        XCTAssertFalse(face.displayName.isEmpty)
        XCTAssertFalse(NSFont(name: face.postScriptName, size: 24) == nil, "PostScript name should resolve to a drawable font")

        let root = try makeTemporaryDirectory()
        let broken = root.appendingPathComponent("broken.otf")
        try Data("not a font".utf8).write(to: broken)
        guard case .unsupported = PreviewInspector.inspect(fileURL: broken, name: broken.lastPathComponent) else {
            return XCTFail("Broken font files should report a helpful error payload")
        }
    }

    func testArchivePurposePresetsMatchDocumentedBehaviour() {
        XCTAssertEqual(ArchivePurpose.universal.recommendedFormat, .zip)
        XCTAssertEqual(ArchivePurpose.universal.recommendedLevel, .balanced)
        XCTAssertTrue(ArchivePurpose.universal.excludesMacMetadata)
        XCTAssertEqual(ArchivePurpose.windows.recommendedFormat, .zip)
        XCTAssertTrue(ArchivePurpose.windows.checksWindowsNames)
        XCTAssertTrue(ArchivePurpose.windows.excludesMacMetadata)
        XCTAssertEqual(ArchivePurpose.mac.recommendedFormat, .zip)
        XCTAssertFalse(ArchivePurpose.mac.excludesMacMetadata)
        XCTAssertEqual(ArchivePurpose.linux.recommendedFormat, .tarGzip)
        XCTAssertEqual(ArchivePurpose.smallest.recommendedFormat, .sevenZip)
        XCTAssertEqual(ArchivePurpose.smallest.recommendedLevel, .maximum)
        XCTAssertEqual(ArchivePurpose.allCases.count, 5)
    }

    func testWindowsFilenameCompatibilityFindsInvalidCharactersReservedNamesAndTrailingDots() throws {
        let root = try makeTemporaryDirectory()
        let clean = root.appendingPathComponent("正常文件夹", isDirectory: true)
        try FileManager.default.createDirectory(at: clean, withIntermediateDirectories: true)
        try "ok".write(to: clean.appendingPathComponent("说明.md"), atomically: true, encoding: .utf8)
        let cleanReport = WindowsFilenameCompatibility.check(urls: [clean])
        XCTAssertEqual(cleanReport.totalIssueCount, 0)
        XCTAssertEqual(cleanReport.checkedCount, 2)

        let source = root.appendingPathComponent("Windows 样本", isDirectory: true)
        let nested = source.appendingPathComponent("子目录", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try "ok".write(to: source.appendingPathComponent("正常文件.txt"), atomically: true, encoding: .utf8)
        try "bad".write(to: source.appendingPathComponent("问号?.txt"), atomically: true, encoding: .utf8)
        try "reserved".write(to: source.appendingPathComponent("CON.txt"), atomically: true, encoding: .utf8)
        try "dot".write(to: nested.appendingPathComponent("结尾点."), atomically: true, encoding: .utf8)
        try "space".write(to: nested.appendingPathComponent("结尾空格 "), atomically: true, encoding: .utf8)
        let report = WindowsFilenameCompatibility.check(urls: [source])
        XCTAssertEqual(report.totalIssueCount, 4)
        XCTAssertTrue(report.issues.contains(where: { $0.path.hasSuffix("问号?.txt") && $0.reason.contains("不允许的字符") }))
        XCTAssertTrue(report.issues.contains(where: { $0.path.hasSuffix("CON.txt") && $0.reason.contains("保留的设备名") }))
        XCTAssertTrue(report.issues.contains(where: { $0.path.hasSuffix("结尾点.") && $0.reason.contains("句点") }))
        XCTAssertTrue(report.issues.contains(where: { $0.path.hasSuffix("结尾空格 ") && $0.reason.contains("空格") }))
        XCTAssertFalse(report.issues.contains(where: { $0.path.hasSuffix("正常文件.txt") }))
    }

    func testArchiveCreationSupportsTARAndMetadataFiltering() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("发布素材", isDirectory: true)
        let nested = source.appendingPathComponent("文档", isDirectory: true)
        let macMetadata = source.appendingPathComponent("__MACOSX", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: macMetadata, withIntermediateDirectories: true)
        try "# 使用说明\n".write(to: nested.appendingPathComponent("说明.md"), atomically: true, encoding: .utf8)
        try "junk".write(to: source.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
        try "junk".write(to: nested.appendingPathComponent("._说明.md"), atomically: true, encoding: .utf8)
        try "junk".write(to: macMetadata.appendingPathComponent("shadow"), atomically: true, encoding: .utf8)
        try "junk".write(to: nested.appendingPathComponent("Thumbs.db"), atomically: true, encoding: .utf8)

        let tarURL = root.appendingPathComponent("发布.tar")
        try ArchiveService.createArchive(sources: [source], destination: tarURL, format: .tar, level: .balanced, excludeMacMetadata: true)
        let tarListing = try ArchiveService.listArchive(at: tarURL)
        XCTAssertEqual(tarListing.kind, .tar)
        let tarFiles = tarListing.files.map(\.path)
        XCTAssertTrue(tarFiles.contains(where: { $0.hasSuffix("文档/说明.md") }))
        XCTAssertFalse(tarFiles.contains(where: { $0.hasSuffix(".DS_Store") || $0.hasSuffix("._说明.md") || $0.hasSuffix("Thumbs.db") || $0.contains("__MACOSX") }))
        let native = try NativeArchiveReader.listArchive(at: tarURL)
        XCTAssertTrue(native.files.contains(where: { $0.path.hasSuffix("文档/说明.md") }))

        for (format, filename, kind) in [(CreatedArchiveFormat.zip, "带元数据.zip", ArchiveKind.zip), (.zip, "清理后.zip", .zip), (.sevenZip, "清理后.7z", .sevenZip), (.tarGzip, "清理后.tar.gz", .tarGzip)] {
            let url = root.appendingPathComponent(filename)
            try ArchiveService.createArchive(sources: [source], destination: url, format: format, level: .balanced, excludeMacMetadata: filename != "带元数据.zip")
            let listing = try ArchiveService.listArchive(at: url)
            XCTAssertEqual(listing.kind, kind, filename)
            let names = listing.files.map(\.name)
            XCTAssertTrue(names.contains("说明.md") || listing.files.contains(where: { $0.path.hasSuffix("文档/说明.md") }), filename)
            if filename == "带元数据.zip" {
                XCTAssertTrue(names.contains(".DS_Store"), "Unfiltered archive should retain Finder metadata")
            } else {
                XCTAssertFalse(listing.files.contains(where: { $0.name == ".DS_Store" || $0.name.hasPrefix("._") || $0.name == "Thumbs.db" || $0.path.contains("__MACOSX") }), filename)
            }
            let output = root.appendingPathComponent("解压-" + filename, isDirectory: true)
            let result = try ArchiveService.extract(listing, to: output)
            XCTAssertFalse(result.extractedURLs.isEmpty, filename)
            XCTAssertTrue(FileManager.default.fileExists(atPath: output.appendingPathComponent("发布素材/文档/说明.md").path), filename)
        }
    }

    func testHoverPreviewSizesDocumentsTwiceAsLargeAndFitsImagesToAspectRatio() throws {
        let desktop = CGSize(width: 1800, height: 1130)
        XCTAssertEqual(HoverPreviewLayout.documentCardSize, CGSize(width: 768, height: 540))
        let document = HoverPreviewLayout.cardSize(
            for: .unsupported("test document"),
            fileURL: URL(fileURLWithPath: "/tmp/document"),
            screenVisibleSize: desktop
        )
        XCTAssertEqual(document, CGSize(width: 768, height: 540))

        let landscape = HoverPreviewLayout.imageCardSize(pixelSize: CGSize(width: 1920, height: 1080), screenVisibleSize: desktop)
        XCTAssertEqual(landscape, CGSize(width: 920, height: 575))
        XCTAssertEqual(landscape.width / landscape.height, 1.6, accuracy: 0.005, "The card follows the landscape image's proportions")

        let portrait = HoverPreviewLayout.imageCardSize(pixelSize: CGSize(width: 1080, height: 1920), screenVisibleSize: desktop)
        XCTAssertEqual(portrait, CGSize(width: 380, height: 708))
        XCTAssertLessThan(portrait.width, portrait.height)

        let compact = HoverPreviewLayout.imageCardSize(pixelSize: CGSize(width: 300, height: 180), screenVisibleSize: desktop)
        XCTAssertEqual(compact, CGSize(width: 340, height: 248))
        let smallScreen = HoverPreviewLayout.imageCardSize(pixelSize: CGSize(width: 1080, height: 1920), screenVisibleSize: CGSize(width: 1024, height: 720))
        XCTAssertLessThanOrEqual(smallScreen.width + HoverPreviewLayout.screenMargin * 2, 1024)
        XCTAssertLessThanOrEqual(smallScreen.height + HoverPreviewLayout.screenMargin * 2, 720)

        let root = try makeTemporaryDirectory()
        let pngURL = root.appendingPathComponent("sample.png")
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 300,
            pixelsHigh: 180,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: pngURL)
        XCTAssertEqual(HoverPreviewLayout.imagePixelSize(at: pngURL), CGSize(width: 300, height: 180))
        let fromPayload = HoverPreviewLayout.cardSize(for: .image(pngURL), fileURL: pngURL, screenVisibleSize: desktop)
        XCTAssertEqual(fromPayload, CGSize(width: 340, height: 248))
    }

    func testHoverPreviewPlacementStaysBesidePointerAndInsideScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1130)
        let size = CGSize(width: 768, height: 540)

        let right = HoverPreviewLayout.placement(cardSize: size, cursor: CGPoint(x: 400, y: 600), visibleFrame: screen)
        XCTAssertEqual(right.side, .right)
        XCTAssertEqual(right.origin, CGPoint(x: 418, y: 36))
        XCTAssertGreaterThanOrEqual(right.origin.x, 400 + HoverPreviewLayout.pointerGap)
        XCTAssertLessThanOrEqual(right.origin.y + size.height, 600)

        let flipped = HoverPreviewLayout.placement(cardSize: size, cursor: CGPoint(x: 1700, y: 600), visibleFrame: screen)
        XCTAssertEqual(flipped.side, .left)
        XCTAssertEqual(flipped.origin, CGPoint(x: 914, y: 36))
        XCTAssertLessThanOrEqual(flipped.origin.x + size.width, 1700 - HoverPreviewLayout.pointerGap)

        let low = HoverPreviewLayout.placement(cardSize: size, cursor: CGPoint(x: 400, y: 30), visibleFrame: screen)
        XCTAssertEqual(low.side, .right)
        XCTAssertEqual(low.origin, CGPoint(x: 418, y: 48))
        XCTAssertGreaterThan(low.origin.y, 30)

        let stickyLeft = HoverPreviewLayout.placement(cardSize: size, cursor: CGPoint(x: 1000, y: 600), visibleFrame: screen, preferredSide: .left)
        XCTAssertEqual(stickyLeft.side, .left)
        XCTAssertEqual(stickyLeft.origin.x, 214)

        let tall = HoverPreviewLayout.placement(cardSize: CGSize(width: 380, height: 708), cursor: CGPoint(x: 500, y: 500), visibleFrame: screen)
        XCTAssertGreaterThanOrEqual(tall.origin.x, HoverPreviewLayout.screenMargin)
        XCTAssertLessThanOrEqual(tall.origin.x + 380 + HoverPreviewLayout.screenMargin, screen.maxX)
        XCTAssertGreaterThanOrEqual(tall.origin.y, HoverPreviewLayout.screenMargin)
        XCTAssertLessThanOrEqual(tall.origin.y + 708 + HoverPreviewLayout.screenMargin, screen.maxY)

        let wideImage = CGSize(width: 920, height: 680)
        for cursorX in stride(from: CGFloat(840), through: 960, by: 10) {
            let placement = HoverPreviewLayout.placement(cardSize: wideImage, cursor: CGPoint(x: cursorX, y: 600), visibleFrame: screen)
            let rect = CGRect(origin: placement.origin, size: placement.size)
            XCTAssertFalse(rect.contains(CGPoint(x: cursorX, y: 600)), "A wide preview must stay beside the pointer even between the two edge-fit zones")
            XCTAssertLessThanOrEqual(placement.size.width, wideImage.width)
            XCTAssertGreaterThanOrEqual(rect.minX, HoverPreviewLayout.screenMargin)
            XCTAssertLessThanOrEqual(rect.maxX, screen.maxX - HoverPreviewLayout.screenMargin)
            let horizontalGap = max(rect.minX - cursorX, cursorX - rect.maxX)
            XCTAssertEqual(horizontalGap, HoverPreviewLayout.pointerGap, accuracy: 0.01)
        }
    }
}
