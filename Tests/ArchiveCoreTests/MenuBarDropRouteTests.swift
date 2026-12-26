import Foundation
import XCTest
@testable import ArchiveCore

final class MenuBarDropRouteTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenzipMenuBarDrop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data("sample".utf8).write(to: url)
        return url
    }

    func testSingleArchiveOpensInMiniWithDetectedKind() throws {
        let cases: [(String, ArchiveKind)] = [
            ("项目备份.zip", .zip),
            ("素材.7z", .sevenZip),
            ("归档.rar", .rar),
            ("清单.tar.gz", .tarGzip),
            ("日志.tar.xz", .tarXz),
            ("单文件.gz", .gzip),
            ("系统镜像.dmg", .diskImage)
        ]
        for (name, expected) in cases {
            let url = try makeFile(name)
            XCTAssertEqual(
                MenuBarDropRoute.resolve([url]),
                .openArchive(url: url.standardizedFileURL, kind: expected),
                name
            )
        }
    }

    func testArchiveDetectionIgnoresLetterCase() throws {
        let url = try makeFile("REPORT.ZIP")
        XCTAssertEqual(MenuBarDropRoute.resolve([url]), .openArchive(url: url.standardizedFileURL, kind: .zip))
    }

    func testFileAndFolderNamedLikeArchivesUseFileBox() throws {
        let plain = try makeFile("旅行照片.jpg")
        XCTAssertEqual(MenuBarDropRoute.resolve([plain]), .fileBox([plain.standardizedFileURL]))

        let disguisedArchive = root.appendingPathComponent("其实是文件夹.zip", isDirectory: true)
        try FileManager.default.createDirectory(at: disguisedArchive, withIntermediateDirectories: true)
        XCTAssertEqual(MenuBarDropRoute.resolve([disguisedArchive]), .fileBox([disguisedArchive.standardizedFileURL]))

        let folder = root.appendingPathComponent("项目资料", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertEqual(MenuBarDropRoute.resolve([folder]), .fileBox([folder.standardizedFileURL]))
    }

    func testMultipleItemsGoToFileBoxTogether() throws {
        let folder = root.appendingPathComponent("素材", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let text = try makeFile("说明.txt")
        let archive = try makeFile("打包.zip")
        XCTAssertEqual(
            MenuBarDropRoute.resolve([text, folder, archive]),
            .fileBox([text.standardizedFileURL, folder.standardizedFileURL, archive.standardizedFileURL])
        )

        let second = try makeFile("另一个.7z")
        XCTAssertEqual(MenuBarDropRoute.resolve([archive, second]), .fileBox([archive.standardizedFileURL, second.standardizedFileURL]))
    }

    func testEmptyAndNonFileInputsAreRejected() throws {
        XCTAssertNil(MenuBarDropRoute.resolve([]))
        XCTAssertNil(MenuBarDropRoute.resolve([URL(string: "https://example.com/archive.zip")!]))

        let text = try makeFile("说明.txt")
        let remote = URL(string: "https://example.com/archive.zip")!
        XCTAssertEqual(MenuBarDropRoute.resolve([remote, text]), .fileBox([text.standardizedFileURL]))
    }
}
