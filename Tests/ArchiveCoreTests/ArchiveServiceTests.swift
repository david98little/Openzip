import CoreFoundation
import Foundation
import XCTest
import zlib
@testable import ArchiveCore

final class ArchiveServiceTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDownWithError() throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories.removeAll()
        try super.tearDownWithError()
    }

    func testParserNormalizesPathsAndFindsSyntheticDirectories() {
        XCTAssertEqual(CreatedArchiveFormat.zip.filenameExtension, "zip")
        XCTAssertEqual(CreatedArchiveFormat.sevenZip.filenameExtension, "7z")
        XCTAssertEqual(CreatedArchiveFormat.tarGzip.filenameExtension, "tar.gz")
        let output = """
        Path = 资料/深层/说明.txt
        Size = 18
        Packed Size = 12
        Modified = 2026-12-20 15:42:04
        Attributes = A_ -rw-r--r--
        Encrypted = +
        CRC = 12345678
        Method = Deflate

        Path = ../外泄.txt
        Size = 4
        Attributes = A_

        Path = /绝对路径.txt
        Size = 5
        Attributes = A_

        """
        let entries = ArchiveService.parseListingOutput(output)

        XCTAssertNotNil(entries.first(where: { $0.path == "资料" && $0.isDirectory && $0.isSynthetic }))
        XCTAssertNotNil(entries.first(where: { $0.path == "资料/深层" && $0.isDirectory && $0.isSynthetic }))
        let file = entries.first(where: { $0.path == "资料/深层/说明.txt" })
        XCTAssertEqual(file?.size, 18)
        XCTAssertEqual(file?.parentPath, "资料/深层")
        XCTAssertEqual(file?.encrypted, true)
        XCTAssertEqual(entries.filter(where: { $0.isUnsafe }).count, 2)
    }

    func testRoundTripCreateListExtractAndPreviewForMainFormats() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("素材", isDirectory: true)
        let nested = source.appendingPathComponent("子目录", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let text = "Openzip 会保留中文文件名。\n第二行用于预览。\n"
        try text.write(to: nested.appendingPathComponent("说明.txt"), atomically: true, encoding: .utf8)

        let cases: [(CreatedArchiveFormat, String, ArchiveKind)] = [
            (.zip, "sample.zip", .zip),
            (.sevenZip, "sample.7z", .sevenZip),
            (.tarGzip, "sample.tar.gz", .tarGzip)
        ]

        for (format, filename, expectedKind) in cases {
            let archiveURL = root.appendingPathComponent(filename)
            try ArchiveService.createArchive(
                sources: [source],
                destination: archiveURL,
                format: format,
                level: .balanced
            )
            let listing = try ArchiveService.listArchive(at: archiveURL)
            XCTAssertEqual(listing.kind, expectedKind, filename)
            XCTAssertNotNil(listing.entries.first(where: { $0.path == "素材/子目录/说明.txt" }), filename)

            let destination = root.appendingPathComponent("解压-" + filename, isDirectory: true)
            let first = try ArchiveService.extract(listing, to: destination)
            let extractedTextURL = destination.appendingPathComponent("素材/子目录/说明.txt")
            XCTAssertEqual(try String(contentsOf: extractedTextURL, encoding: .utf8), text, filename)
            XCTAssertFalse(first.extractedURLs.isEmpty)

            let second = try ArchiveService.extract(listing, to: destination)
            XCTAssertTrue(second.extractedURLs.contains(where: { $0.lastPathComponent == "素材 2" }), filename)

            let entry = try XCTUnwrap(listing.entries.first(where: { $0.path == "素材/子目录/说明.txt" }))
            let preview = try ArchiveService.preparePreview(for: entry, in: listing)
            XCTAssertEqual(try String(contentsOf: preview.fileURL, encoding: .utf8), text, filename)
        }
    }

    func testSelectiveExtractionUsesSelectedItemName() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("素材/子目录", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "selected".write(to: source.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let archiveURL = root.appendingPathComponent("selected.zip")
        try ArchiveService.createArchive(
            sources: [root.appendingPathComponent("素材", isDirectory: true)],
            destination: archiveURL,
            format: .zip,
            level: .balanced
        )
        let listing = try ArchiveService.listArchive(at: archiveURL)
        let entry = try XCTUnwrap(listing.entries.first(where: { $0.path == "素材/子目录/a.txt" }))
        let destination = root.appendingPathComponent("out", isDirectory: true)
        let result = try ArchiveService.extract(listing, entries: [entry], to: destination)
        XCTAssertEqual(result.extractedURLs.map(\.lastPathComponent), ["a.txt"])
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("a.txt"), encoding: .utf8), "selected")
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("素材").path))
    }

    func testEditingZIPAnd7ZAddsAndRemovesEntries() throws {
        let root = try makeTemporaryDirectory()
        let first = root.appendingPathComponent("first.txt")
        let second = root.appendingPathComponent("second.txt")
        try "one".write(to: first, atomically: true, encoding: .utf8)
        try "two".write(to: second, atomically: true, encoding: .utf8)

        for ext in ["zip", "7z"] {
            let archiveURL = root.appendingPathComponent("edit." + ext)
            try ArchiveService.createArchive(
                sources: [first],
                destination: archiveURL,
                format: ext == "zip" ? .zip : .sevenZip,
                level: .balanced
            )
            try ArchiveService.updateArchive(at: archiveURL, action: .add([second]))
            var listing = try ArchiveService.listArchive(at: archiveURL)
            XCTAssertNotNil(listing.entries.first(where: { $0.name == "second.txt" }), ext)

            let entry = try XCTUnwrap(listing.entries.first(where: { $0.name == "first.txt" }))
            try ArchiveService.updateArchive(at: archiveURL, action: .remove([entry]))
            listing = try ArchiveService.listArchive(at: archiveURL)
            XCTAssertNil(listing.entries.first(where: { $0.name == "first.txt" }), ext)
            XCTAssertNotNil(listing.entries.first(where: { $0.name == "second.txt" }), ext)
        }
    }

    func testEncryptedArchivesAskForPasswordAndUnlockWithCorrectOne() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("secret.txt")
        try "classified".write(to: source, atomically: true, encoding: .utf8)

        for ext in ["zip", "7z"] {
            let archiveURL = root.appendingPathComponent("secret." + ext)
            try ArchiveService.createArchive(
                sources: [source],
                destination: archiveURL,
                format: ext == "zip" ? .zip : .sevenZip,
                level: .balanced,
                password: "Correct-42!"
            )

            var listing: ArchiveListing?
            do {
                listing = try ArchiveService.listArchive(at: archiveURL)
                XCTAssertEqual(listing?.containsEncryptedEntries, true, ext)
            } catch let error as ArchiveError {
                guard case .passwordRequired = error else {
                    XCTFail("Unexpected error without password for \(ext): \(error)")
                    continue
                }
            }

            if ext == "7z" {
                XCTAssertThrowsError(try ArchiveService.listArchive(at: archiveURL, password: "wrong")) { error in
                    if case ArchiveError.wrongPassword = error { return }
                    if case ArchiveError.passwordRequired = error { return }
                    XCTFail("Expected a password error, got \(error)")
                }
            }

            let unlocked = try ArchiveService.listArchive(at: archiveURL, password: "Correct-42!")
            let entry = try XCTUnwrap(unlocked.entries.first(where: { !$0.isDirectory }))
            XCTAssertThrowsError(try ArchiveService.preparePreview(for: entry, in: unlocked, password: "wrong")) { error in
                if case ArchiveError.wrongPassword = error { return }
                if case ArchiveError.passwordRequired = error { return }
                XCTFail("Expected a password error while previewing, got \(error)")
            }
            let preview = try ArchiveService.preparePreview(for: entry, in: unlocked, password: "Correct-42!")
            XCTAssertEqual(try String(contentsOf: preview.fileURL, encoding: .utf8), "classified")

            if listing == nil { continue }
            let destination = root.appendingPathComponent("encrypted-out-" + ext, isDirectory: true)
            XCTAssertThrowsError(try ArchiveService.extract(try XCTUnwrap(listing), to: destination)) { error in
                if case ArchiveError.passwordRequired = error { return }
                if case ArchiveError.wrongPassword = error { return }
                XCTFail("Expected a password error, got \(error)")
            }
        }
    }

    func testNonASCIIPasswordGuidanceUsesPlainEngineWording() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("secret.txt")
        try "classified".write(to: source, atomically: true, encoding: .utf8)

        for (ext, format) in [("zip", CreatedArchiveFormat.zip), ("7z", .sevenZip)] {
            let destination = root.appendingPathComponent("中文密码." + ext)
            XCTAssertThrowsError(try ArchiveService.createArchive(
                sources: [source],
                destination: destination,
                format: format,
                level: .balanced,
                password: "密码123"
            )) { error in
                let message = error.localizedDescription
                XCTAssertTrue(message.contains("内置引擎"), message)
                XCTAssertFalse(message.contains("个人版"), message)
            }
        }
    }

    func testSplitArchivePublishesFirstVolumeAndRemainsReadable() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("volume.txt")
        try "volume".write(to: source, atomically: true, encoding: .utf8)
        let destination = root.appendingPathComponent("split.zip")
        try ArchiveService.createArchive(
            sources: [source],
            destination: destination,
            format: .zip,
            level: .balanced,
            volumeMegabytes: 100
        )
        let first = URL(fileURLWithPath: destination.path + ".001")
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(ArchiveKind.detect(from: first), .zip)
        let listing = try ArchiveService.listArchive(at: first)
        XCTAssertNotNil(listing.entries.first(where: { $0.name == "volume.txt" }))
    }

    func testNativeQuickLookReaderReadsZIPAndTarGzipWithoutHelperProcess() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("空格预览/子目录", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let content = "系统快速预览不需要启动外部进程。\n第二行。\n"
        try content.write(to: source.appendingPathComponent("说明.txt"), atomically: true, encoding: .utf8)

        for (format, name, kind) in [
            (CreatedArchiveFormat.zip, "native.zip", ArchiveKind.zip),
            (CreatedArchiveFormat.tarGzip, "native.tar.gz", ArchiveKind.tarGzip)
        ] {
            let archiveURL = root.appendingPathComponent(name)
            try ArchiveService.createArchive(
                sources: [root.appendingPathComponent("空格预览", isDirectory: true)],
                destination: archiveURL,
                format: format,
                level: .balanced
            )
            XCTAssertTrue(NativeArchiveReader.supports(archiveURL), name)
            let listing = try NativeArchiveReader.listArchive(at: archiveURL)
            XCTAssertEqual(listing.kind, kind, name)
            let entry = try XCTUnwrap(listing.entries.first(where: { $0.path == "空格预览/子目录/说明.txt" }), name)
            let artifact = try NativeArchiveReader.preparePreview(for: entry, in: listing)
            XCTAssertEqual(try String(contentsOf: artifact.fileURL, encoding: .utf8), content, name)
        }
    }

    func testNativeQuickLookReaderMarksEncryptedZIPEntry() throws {
        let root = try makeTemporaryDirectory()
        let source = root.appendingPathComponent("secret.txt")
        try "secret".write(to: source, atomically: true, encoding: .utf8)
        let archiveURL = root.appendingPathComponent("secret.zip")
        try ArchiveService.createArchive(
            sources: [source],
            destination: archiveURL,
            format: .zip,
            level: .balanced,
            password: "Correct-42!"
        )
        let listing = try NativeArchiveReader.listArchive(at: archiveURL)
        let entry = try XCTUnwrap(listing.entries.first(where: { $0.name == "secret.txt" }))
        XCTAssertTrue(entry.encrypted)
        XCTAssertThrowsError(try NativeArchiveReader.preparePreview(for: entry, in: listing)) { error in
            if case ArchiveError.passwordRequired = error { return }
            XCTFail("Expected encrypted entry to be rejected, got \(error)")
        }
    }

    func testLegacyEncodedZIPNamesPreviewAndExtractionMatchBetweenBothReaders() throws {
        let root = try makeTemporaryDirectory()
        let archiveURL = root.appendingPathComponent("旧式归档.zip")
        let folder = "示例资料"
        let fileName = "SAMPLE_DATA_城市道路用地.geojson"
        let content = Data(#"{"type":"FeatureCollection","features":[]}"#.utf8)
        try makeLegacyGBKZip(
            at: archiveURL,
            entries: [(folder + "/" + fileName, content), (folder + "/", Data())]
        )

        let appListing = try ArchiveService.listArchive(at: archiveURL)
        let quickLookListing = try NativeArchiveReader.listArchive(at: archiveURL)
        let expectedPath = folder + "/" + fileName
        XCTAssertEqual(Set(appListing.entries.map(\.id)), Set(quickLookListing.entries.map(\.id)))
        XCTAssertEqual(appListing.entries.first(where: { $0.id == expectedPath })?.name, fileName)
        XCTAssertEqual(appListing.entries.first(where: { $0.id == folder })?.name, folder)
        XCTAssertTrue(appListing.entries.contains(where: { $0.isUnsafe }) == false)

        let entry = try XCTUnwrap(appListing.entries.first(where: { $0.id == expectedPath }))
        XCTAssertNotEqual(entry.rawPath, expectedPath, "The engine spelling must remain available for selection commands")

        let preview = try ArchiveService.preparePreview(for: entry, in: appListing)
        defer { try? FileManager.default.removeItem(at: preview.directory) }
        XCTAssertEqual(preview.fileURL.lastPathComponent, fileName)
        XCTAssertEqual(try Data(contentsOf: preview.fileURL), content)

        let allDestination = root.appendingPathComponent("全部解压", isDirectory: true)
        let allResult = try ArchiveService.extract(appListing, to: allDestination)
        XCTAssertEqual(allResult.extractedURLs.map(\.lastPathComponent), [folder])
        XCTAssertEqual(try Data(contentsOf: allDestination.appendingPathComponent(expectedPath)), content)

        let selectedDestination = root.appendingPathComponent("所选解压", isDirectory: true)
        let selectedResult = try ArchiveService.extract(appListing, entries: [entry], to: selectedDestination)
        XCTAssertEqual(selectedResult.extractedURLs.map(\.lastPathComponent), [fileName])
        XCTAssertEqual(try Data(contentsOf: selectedDestination.appendingPathComponent(fileName)), content)

        XCTAssertFalse(appListing.canEdit, "Archives with engine-escaped names stay read-only rather than editing the wrong entry")
    }

    func testEncryptedLegacyNamedZIPUsesPasswordForPreviewAndSelectedExtraction() throws {
        let root = try makeTemporaryDirectory()
        let originalName = "abcdefgh.txt"
        let legacyName = "城城城城.txt"
        let content = "旧式编码加密内容"
        let source = root.appendingPathComponent(originalName)
        try content.write(to: source, atomically: true, encoding: .utf8)
        let archiveURL = root.appendingPathComponent("旧式加密.zip")
        let password = "Secret-42!"
        try ArchiveService.createArchive(sources: [source], destination: archiveURL, format: .zip, level: .balanced, password: password)

        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let oldBytes = Array(originalName.utf8)
        let newBytes = Array(try XCTUnwrap(legacyName.data(using: gb)))
        XCTAssertEqual(oldBytes.count, newBytes.count)
        var raw = Array(try Data(contentsOf: archiveURL))
        var replaced = 0
        var index = 0
        while index + oldBytes.count <= raw.count {
            if Array(raw[index..<(index + oldBytes.count)]) == oldBytes {
                raw.replaceSubrange(index..<(index + oldBytes.count), with: newBytes)
                replaced += 1
                index += newBytes.count
            } else {
                index += 1
            }
        }
        XCTAssertEqual(replaced, 2, "Local and central headers both carry the filename")
        try Data(raw).write(to: archiveURL)

        let listing: ArchiveListing
        do {
            listing = try ArchiveService.listArchive(at: archiveURL)
        } catch let error as ArchiveError {
            guard case .passwordRequired = error else { throw error }
            listing = try ArchiveService.listArchive(at: archiveURL, password: password)
        }
        let entry = try XCTUnwrap(listing.entries.first(where: { !$0.isDirectory }))
        XCTAssertEqual(entry.name, legacyName)
        XCTAssertTrue(entry.encrypted)

        let preview = try ArchiveService.preparePreview(for: entry, in: listing, password: password)
        defer { try? FileManager.default.removeItem(at: preview.directory) }
        XCTAssertEqual(preview.fileURL.lastPathComponent, legacyName)
        XCTAssertEqual(try String(contentsOf: preview.fileURL, encoding: .utf8), content)

        let destination = root.appendingPathComponent("所选解压", isDirectory: true)
        let result = try ArchiveService.extract(listing, entries: [entry], to: destination, password: password)
        XCTAssertEqual(result.extractedURLs.map(\.lastPathComponent), [legacyName])
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent(legacyName), encoding: .utf8), content)
    }

    func testNativeTARReaderDecodesLegacyGBKNamesAndSupportsSelection() throws {
        let root = try makeTemporaryDirectory()
        let archiveURL = root.appendingPathComponent("旧式归档.tar")
        let path = "示例目录/说明.txt"
        let content = Data("TAR 旧式文件名".utf8)
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let nameBytes = Array(try XCTUnwrap(path.data(using: gb)))
        var header = [UInt8](repeating: 0, count: 512)
        header.replaceSubrange(0..<nameBytes.count, with: nameBytes)
        func writeASCII(_ value: String, at offset: Int, count: Int) {
            let bytes = Array(value.utf8)
            header.replaceSubrange(offset..<(offset + min(count, bytes.count)), with: bytes.prefix(count))
        }
        writeASCII("0000644", at: 100, count: 8)
        writeASCII("0000000", at: 108, count: 8)
        writeASCII("0000000", at: 116, count: 8)
        writeASCII(String(format: "%011o", content.count), at: 124, count: 12)
        writeASCII(String(format: "%011o", 0), at: 136, count: 12)
        header.replaceSubrange(148..<156, with: [UInt8](repeating: 0x20, count: 8))
        header[156] = UInt8(ascii: "0")
        writeASCII("ustar", at: 257, count: 6)
        writeASCII("00", at: 263, count: 2)
        let checksum = header.reduce(0) { $0 + Int($1) }
        writeASCII(String(format: "%06o", checksum) + "\0 ", at: 148, count: 8)
        var archive = Data(header)
        archive.append(content)
        archive.append(Data(count: (512 - content.count % 512) % 512))
        archive.append(Data(count: 1024))
        try archive.write(to: archiveURL)

        let native = try NativeArchiveReader.listArchive(at: archiveURL)
        XCTAssertNotNil(native.entries.first(where: { $0.path == path && !$0.isDirectory }))
        let nativeEntry = try XCTUnwrap(native.entries.first(where: { $0.path == path && !$0.isDirectory }))
        let nativePreview = try NativeArchiveReader.preparePreview(for: nativeEntry, in: native)
        defer { try? FileManager.default.removeItem(at: nativePreview.directory) }
        XCTAssertEqual(try Data(contentsOf: nativePreview.fileURL), content)

        let listed = try ArchiveService.listArchive(at: archiveURL)
        let entry = try XCTUnwrap(listed.entries.first(where: { $0.path == path && !$0.isDirectory }))
        let preview = try ArchiveService.preparePreview(for: entry, in: listed)
        defer { try? FileManager.default.removeItem(at: preview.directory) }
        XCTAssertEqual(preview.fileURL.lastPathComponent, "说明.txt")
        XCTAssertEqual(try Data(contentsOf: preview.fileURL), content)
        let destination = root.appendingPathComponent("TAR解压", isDirectory: true)
        let result = try ArchiveService.extract(listed, entries: [entry], to: destination)
        XCTAssertEqual(result.extractedURLs.map(\.lastPathComponent), ["说明.txt"])
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("说明.txt")), content)
    }

    func testLegacySymlinkTargetsSurviveFullAndSelectedDirectoryExtraction() throws {
        let root = try makeTemporaryDirectory()
        let folder = "资料"
        let targetPath = folder + "/城.txt"
        let linkPath = folder + "/link.txt"
        let content = Data("旧式编码符号链接目标".utf8)
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let targetRaw = try XCTUnwrap("城.txt".data(using: gb))
        let archiveURL = root.appendingPathComponent("旧式链接.zip")
        try makeLegacyGBKZip(
            at: archiveURL,
            entries: [(targetPath, content), (linkPath, Data())],
            symlinks: [linkPath: targetRaw]
        )
        let listing = try ArchiveService.listArchive(at: archiveURL)
        let directory = listing.entries.first(where: { $0.path == folder && $0.isDirectory })
        XCTAssertNotNil(directory)

        let allDestination = root.appendingPathComponent("全部", isDirectory: true)
        let all = try ArchiveService.extract(listing, to: allDestination)
        XCTAssertEqual(all.extractedURLs.map(\.lastPathComponent), [folder])
        let extractedFolder = allDestination.appendingPathComponent(folder)
        XCTAssertEqual(try Data(contentsOf: extractedFolder.appendingPathComponent("城.txt")), content)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: extractedFolder.appendingPathComponent("link.txt").path), "城.txt")
        XCTAssertEqual(try Data(contentsOf: extractedFolder.appendingPathComponent("link.txt")), content)

        let selectedDestination = root.appendingPathComponent("所选", isDirectory: true)
        let selected = try ArchiveService.extract(listing, entries: [try XCTUnwrap(directory)], to: selectedDestination)
        XCTAssertEqual(selected.extractedURLs.map(\.lastPathComponent), [folder])
        let selectedFolder = selectedDestination.appendingPathComponent(folder)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: selectedFolder.appendingPathComponent("link.txt").path), "城.txt")
        XCTAssertEqual(try Data(contentsOf: selectedFolder.appendingPathComponent("link.txt")), content)
    }

    func testFilenameCodecRecoversEscapedBytesAndDOSNames() {
        XCTAssertEqual(ArchiveNameCodec.restoreRawBytes("\u{EFB3}\u{EFC7}"), Data([0xB3, 0xC7]))
        XCTAssertEqual(ArchiveNameCodec.canonicalComponent(fromEngine: "\u{EFB3}\u{EFC7}"), "城")
        XCTAssertEqual(ArchiveNameCodec.canonicalComponent(fromEngine: String(dosBytes: [0x63, 0x61, 0x66, 0x82])), "café")
        XCTAssertEqual(ArchiveNameCodec.canonicalComponent(fromEngine: String(dosBytes: [0x8E, 0x6E, 0x64, 0x65, 0x72, 0x75, 0x6E, 0x67, 0x2E, 0x74, 0x78, 0x74])), "Änderung.txt")
        XCTAssertEqual(ArchiveNameCodec.canonicalComponent(fromEngine: String(dosBytes: [0x81, 0x62, 0x65, 0x72, 0x2E, 0x74, 0x78, 0x74])), "über.txt")
        XCTAssertEqual(ArchiveNameCodec.canonicalComponent(fromEngine: "已命名.md"), "已命名.md")
    }

    private func makeLegacyGBKZip(at url: URL, entries: [(String, Data)], symlinks: [String: Data] = [:]) throws {
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        var archive = Data()
        var directory = Data()
        for (name, storedPayload) in entries {
            let payload = symlinks[name] ?? storedPayload
            let unixMode: UInt32 = symlinks[name] != nil ? 0xA1FF : (name.hasSuffix("/") ? 0x41ED : 0x81A4)
            let externalAttributes = unixMode << 16
            let nameData = try XCTUnwrap(name.data(using: gb), "Name must be representable in GB18030")
            let checksum = payload.withUnsafeBytes { raw in
                UInt32(crc32(0, raw.bindMemory(to: Bytef.self).baseAddress, uInt(payload.count)))
            }
            let localOffset = UInt32(archive.count)
            archive.appendLE(UInt32(0x04034b50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(checksum)
            archive.appendLE(UInt32(payload.count))
            archive.appendLE(UInt32(payload.count))
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0))
            archive.append(nameData)
            archive.append(payload)

            directory.appendLE(UInt32(0x02014b50))
            directory.appendLE(UInt16(0x0314))
            directory.appendLE(UInt16(20))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(checksum)
            directory.appendLE(UInt32(payload.count))
            directory.appendLE(UInt32(payload.count))
            directory.appendLE(UInt16(nameData.count))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(externalAttributes)
            directory.appendLE(localOffset)
            directory.append(nameData)
        }
        let directoryOffset = UInt32(archive.count)
        archive.append(directory)
        archive.appendLE(UInt32(0x06054b50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt32(directory.count))
        archive.appendLE(directoryOffset)
        archive.appendLE(UInt16(0))
        try archive.write(to: url)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchiveCoreTests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryDirectories.append(url)
        return url
    }
}

private extension Array where Element == ArchiveEntry {
    func filter(where predicate: (ArchiveEntry) throws -> Bool) rethrows -> [ArchiveEntry] {
        try filter(predicate)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}

private extension String {
    init(dosBytes: [UInt8]) {
        var view = String.UnicodeScalarView()
        for byte in dosBytes {
            if byte < 0x80 {
                view.append(UnicodeScalar(byte))
            } else {
                view.append(UnicodeScalar(0xEF00 + Int(byte))!)
            }
        }
        self = String(view)
    }
}
