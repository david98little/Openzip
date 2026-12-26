import CoreFoundation
import Foundation
import zlib

/// In-process reader used by the sandboxed Quick Look extension.
/// It deliberately covers the formats that can be read safely without launching a helper.
public enum NativeArchiveReader {
    private struct Record {
        let path: String
        let rawPath: String
        let name: String
        let isDirectory: Bool
        let size: UInt64
        let packedSize: UInt64?
        let modified: Date?
        let crc: UInt32?
        let method: String?
        let encrypted: Bool
        let isUnsafe: Bool
        let dataOffset: Int?
        let compressedSize: Int?
        let methodID: UInt16?
        let flags: UInt16?
        let isSymlink: Bool
    }

    private struct EOCD {
        let entryCount: Int
        let directorySize: Int
        let directoryOffset: Int
    }

    public static func supports(_ url: URL) -> Bool {
        switch ArchiveKind.detect(from: url) {
        case .zip, .tar, .gzip, .tarGzip: return true
        default: return false
        }
    }

    public static func supportedFormatMessage(for url: URL) -> String {
        let kind = ArchiveKind.detect(from: url)
        if kind == .zip || kind == .tar || kind == .gzip || kind == .tarGzip {
            return "系统空格预览可以直接读取 ZIP、TAR、GZ 和 TAR.GZ。"
        }
        return "系统空格预览当前直接支持 ZIP、TAR、GZ 和 TAR.GZ。这个格式请用 Openzip 打开查看。"
    }

    public static func listArchive(at url: URL) throws -> ArchiveListing {
        let kind = ArchiveKind.detect(from: url)
        switch kind {
        case .zip:
            let data = try mappedData(url)
            let records = try zipRecords(data)
            return ArchiveListing(url: url, kind: kind, entries: makeEntries(records))
        case .tar:
            let data = try mappedData(url)
            let records = try tarRecords(data)
            return ArchiveListing(url: url, kind: kind, entries: makeEntries(records))
        case .gzip:
            let compressed = try mappedData(url)
            let content = try inflateGzip(compressed, maximumOutput: 512 * 1024 * 1024)
            var name = url.deletingPathExtension().lastPathComponent
            if name.isEmpty { name = "解压内容" }
            let normalized = normalizePath(name)
            guard let normalized, !normalized.unsafe else { throw ArchiveError.unsafeEntries }
            let record = Record(
                path: normalized.path,
                rawPath: name,
                name: name,
                isDirectory: false,
                size: UInt64(content.count),
                packedSize: UInt64(compressed.count),
                modified: nil,
                crc: nil,
                method: "Gzip",
                encrypted: false,
                isUnsafe: false,
                dataOffset: nil,
                compressedSize: nil,
                methodID: nil,
                flags: nil,
                isSymlink: false
            )
            return ArchiveListing(url: url, kind: kind, entries: makeEntries([record]))
        case .tarGzip:
            let compressed = try mappedData(url)
            let tar = try inflateGzip(compressed, maximumOutput: 512 * 1024 * 1024)
            let records = try tarRecords(tar)
            return ArchiveListing(url: url, kind: kind, entries: makeEntries(records))
        default:
            throw ArchiveError.unsupported(supportedFormatMessage(for: url))
        }
    }

    public static func preparePreview(
        for entry: ArchiveEntry,
        in archive: ArchiveListing,
        maximumBytes: Int = 80 * 1024 * 1024
    ) throws -> FilePreviewArtifact {
        guard !entry.isDirectory else {
            throw ArchiveError.unsupported("文件夹不能直接预览，请进入文件夹选择一个文件。")
        }
        guard !entry.isUnsafe else { throw ArchiveError.unsafeEntries }
        guard entry.size <= UInt64(maximumBytes) else {
            throw ArchiveError.previewTooLarge("这个文件解压后超过 80 MB。请用 Openzip 打开或解压后查看。")
        }
        let content = try extractedData(for: entry, in: archive, maximumOutput: maximumBytes)
        return try writePreview(content, name: entry.name)
    }

    /// In-process extraction for archives whose legacy names the engine cannot
    /// match as command-line selectors. Paths are canonical and used only inside
    /// a private staging directory owned by ArchiveService.
    static func extract(_ archive: ArchiveListing, entries selected: [ArchiveEntry], to staging: URL) throws {
        guard !selected.isEmpty else { return }
        guard !selected.contains(where: { $0.isUnsafe }) else { throw ArchiveError.unsafeEntries }
        let fileManager = FileManager.default
        let selectedPaths = Set(selected.map(\.path))
        let directoryPrefixes = selected.filter(\.isDirectory).map { $0.path + "/" }
        let extractionLimit = 2 * 1024 * 1024 * 1024
        let targets = archive.entries.filter { entry in
            guard !entry.isUnsafe else { return false }
            return selectedPaths.contains(entry.path) || directoryPrefixes.contains(where: { entry.path.hasPrefix($0) })
        }.sorted { $0.path.count < $1.path.count }
        for entry in targets {
            let destination = staging.appendingPathComponent(entry.path).standardizedFileURL
            guard destination.path.hasPrefix(staging.standardizedFileURL.path + "/") else {
                throw ArchiveError.unsafeEntries
            }
            if entry.isDirectory {
                try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            } else {
                let content = try extractedData(for: entry, in: archive, maximumOutput: extractionLimit)
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: destination, options: .atomic)
            }
        }
    }

    private static func extractedData(for entry: ArchiveEntry, in archive: ArchiveListing, maximumOutput: Int) throws -> Data {
        guard !entry.isDirectory else { throw ArchiveError.unsupported("文件夹不能直接预览，请进入文件夹选择一个文件。") }
        guard !entry.isUnsafe else { throw ArchiveError.unsafeEntries }
        guard !entry.encrypted else { throw ArchiveError.passwordRequired }
        switch archive.kind {
        case .zip:
            let data = try mappedData(archive.url)
            let records = try zipRecords(data)
            guard let record = records.first(where: { $0.path == entry.path }) else {
                throw ArchiveError.commandFailed("压缩包里没有找到“\(entry.name)”。")
            }
            return try zipData(for: record, in: data, maximumOutput: maximumOutput)
        case .tar:
            let data = try mappedData(archive.url)
            let records = try tarRecords(data)
            guard let record = records.first(where: { $0.path == entry.path }), !record.isSymlink,
                  let start = record.dataOffset, let length = record.compressedSize else {
                throw ArchiveError.unsupported("这个 TAR 项目是链接或特殊文件，暂不直接预览。")
            }
            guard start >= 0, length >= 0, start + length <= data.count else {
                throw ArchiveError.commandFailed("TAR 条目数据不完整。")
            }
            return data.subdata(in: start..<(start + length))
        case .gzip:
            let compressed = try mappedData(archive.url)
            return try inflateGzip(compressed, maximumOutput: maximumOutput)
        case .tarGzip:
            let compressed = try mappedData(archive.url)
            let tarLimit = max(512 * 1024 * 1024, maximumOutput)
            let tar = try inflateGzip(compressed, maximumOutput: tarLimit)
            let records = try tarRecords(tar)
            guard let record = records.first(where: { $0.path == entry.path }), !record.isSymlink,
                  let start = record.dataOffset, let length = record.compressedSize else {
                throw ArchiveError.unsupported("这个 TAR 项目是链接或特殊文件，暂不直接预览。")
            }
            guard start >= 0, length >= 0, start + length <= tar.count else {
                throw ArchiveError.commandFailed("TAR 条目数据不完整。")
            }
            return tar.subdata(in: start..<(start + length))
        default:
            throw ArchiveError.unsupported(supportedFormatMessage(for: archive.url))
        }
    }

    // MARK: - ZIP

    private static func zipRecords(_ data: Data) throws -> [Record] {
        let eocd = try findEOCD(data)
        guard eocd.directoryOffset >= 0, eocd.directorySize >= 0,
              eocd.directoryOffset + eocd.directorySize <= data.count else {
            throw ArchiveError.commandFailed("ZIP 中央目录不完整。")
        }

        var records: [Record] = []
        var cursor = eocd.directoryOffset
        let directoryEnd = eocd.directoryOffset + eocd.directorySize
        for _ in 0..<eocd.entryCount {
            guard cursor + 46 <= directoryEnd, u32(data, cursor) == 0x02014b50 else {
                throw ArchiveError.commandFailed("ZIP 中央目录格式不正确。")
            }
            let flags = u16(data, cursor + 8)
            let method = u16(data, cursor + 10)
            let dosTime = u16(data, cursor + 12)
            let dosDate = u16(data, cursor + 14)
            let crc = u32(data, cursor + 16)
            var compressed = UInt64(u32(data, cursor + 20))
            var uncompressed = UInt64(u32(data, cursor + 24))
            let nameLength = Int(u16(data, cursor + 28))
            let extraLength = Int(u16(data, cursor + 30))
            let commentLength = Int(u16(data, cursor + 32))
            let diskStart = u32(data, cursor + 34)
            let externalAttributes = u32(data, cursor + 38)
            var localOffset = UInt64(u32(data, cursor + 42))
            let nameStart = cursor + 46
            let extraStart = nameStart + nameLength
            let next = extraStart + extraLength + commentLength
            guard next <= directoryEnd else {
                throw ArchiveError.commandFailed("ZIP 目录条目超出文件范围。")
            }

            if compressed == 0xffffffff || uncompressed == 0xffffffff || localOffset == 0xffffffff || diskStart == 0xffff {
                var p = extraStart
                let end = extraStart + extraLength
                while p + 4 <= end {
                    let fieldID = u16(data, p)
                    let fieldSize = Int(u16(data, p + 2))
                    let valueStart = p + 4
                    let valueEnd = valueStart + fieldSize
                    guard valueEnd <= end else { break }
                    if fieldID == 0x0001 {
                        var q = valueStart
                        if uncompressed == 0xffffffff, q + 8 <= valueEnd {
                            uncompressed = u64(data, q); q += 8
                        }
                        if compressed == 0xffffffff, q + 8 <= valueEnd {
                            compressed = u64(data, q); q += 8
                        }
                        if localOffset == 0xffffffff, q + 8 <= valueEnd {
                            localOffset = u64(data, q); q += 8
                        }
                        break
                    }
                    p = valueEnd
                }
            }

            let nameData = data.subdata(in: nameStart..<extraStart)
            let rawName = decodeName(nameData, utf8Flag: (flags & 0x0800) != 0)
            guard !rawName.isEmpty, compressed <= UInt64(Int.max), uncompressed <= UInt64(Int.max), localOffset <= UInt64(Int.max) else {
                throw ArchiveError.commandFailed("ZIP 条目大小超出当前快速预览支持的范围。")
            }
            let normalized = normalizePath(rawName)
            guard let normalized else {
                cursor = next
                continue
            }
            let unixMode = UInt16((externalAttributes >> 16) & 0xffff)
            let isDirectory = rawName.hasSuffix("/") || (unixMode & 0xf000) == 0x4000
            let isSymlink = (unixMode & 0xf000) == 0xa000
            let modified = NativeArchiveReader.dosDate(dosDate, time: dosTime)
            let safePath = normalized.unsafe ? "unsafe:" + rawName : normalized.path
            let entryName = normalized.unsafe ? rawName : (normalized.path as NSString).lastPathComponent
            records.append(Record(
                path: safePath,
                rawPath: rawName,
                name: entryName,
                isDirectory: isDirectory,
                size: isDirectory ? 0 : uncompressed,
                packedSize: compressed,
                modified: modified,
                crc: crc,
                method: methodName(method),
                encrypted: (flags & 0x0001) != 0,
                isUnsafe: normalized.unsafe,
                dataOffset: nil,
                compressedSize: Int(compressed),
                methodID: method,
                flags: flags,
                isSymlink: isSymlink
            ))
            cursor = next
        }
        return records
    }

    private static func findEOCD(_ data: Data) throws -> EOCD {
        guard data.count >= 22 else { throw ArchiveError.commandFailed("这个 ZIP 文件不完整。") }
        let lower = max(0, data.count - 22 - 65535)
        var eocdOffset: Int?
        var index = data.count - 22
        while index >= lower {
            if u32(data, index) == 0x06054b50 {
                let commentLength = Int(u16(data, index + 20))
                if index + 22 + commentLength == data.count {
                    eocdOffset = index
                    break
                }
            }
            index -= 1
        }
        guard let eocdOffset else { throw ArchiveError.commandFailed("没有找到 ZIP 目录。这个文件可能不是标准 ZIP，或者已损坏。") }
        var count = Int(u16(data, eocdOffset + 10))
        var directorySize = Int(u32(data, eocdOffset + 12))
        var directoryOffset = Int(u32(data, eocdOffset + 16))

        if count == 0xffff || directorySize == 0xffffffff || directoryOffset == 0xffffffff {
            let locator = eocdOffset - 20
            guard locator >= 0, u32(data, locator) == 0x07064b50 else {
                throw ArchiveError.commandFailed("ZIP64 目录定位信息缺失。")
            }
            let zip64Offset = u64(data, locator + 8)
            guard zip64Offset <= UInt64(Int.max) else { throw ArchiveError.commandFailed("ZIP64 目录超出支持范围。") }
            let offset = Int(zip64Offset)
            guard offset >= 0, offset + 56 <= data.count, u32(data, offset) == 0x06064b50 else {
                throw ArchiveError.commandFailed("ZIP64 目录不完整。")
            }
            let count64 = u64(data, offset + 32)
            let size64 = u64(data, offset + 40)
            let directoryOffset64 = u64(data, offset + 48)
            guard count64 <= UInt64(Int.max), size64 <= UInt64(Int.max), directoryOffset64 <= UInt64(Int.max) else {
                throw ArchiveError.commandFailed("ZIP64 目录超出支持范围。")
            }
            count = Int(count64)
            directorySize = Int(size64)
            directoryOffset = Int(directoryOffset64)
        }
        return EOCD(entryCount: count, directorySize: directorySize, directoryOffset: directoryOffset)
    }

    private static func zipData(for record: Record, in data: Data, maximumOutput: Int) throws -> Data {
        guard !record.isSymlink else {
            throw ArchiveError.unsupported("这个项目是符号链接，系统快速预览不会打开它指向的位置。")
        }
        guard !record.encrypted else { throw ArchiveError.passwordRequired }
        guard let compressedSize = record.compressedSize, let method = record.methodID else {
            throw ArchiveError.commandFailed("ZIP 条目缺少压缩信息。")
        }
        let localOffset = try zipLocalOffset(for: record, in: data)
        guard localOffset + 30 <= data.count, u32(data, localOffset) == 0x04034b50 else {
            throw ArchiveError.commandFailed("ZIP 本地文件头不完整。")
        }
        let nameLength = Int(u16(data, localOffset + 26))
        let extraLength = Int(u16(data, localOffset + 28))
        let start = localOffset + 30 + nameLength + extraLength
        guard start >= 0, compressedSize >= 0, start + compressedSize <= data.count else {
            throw ArchiveError.commandFailed("ZIP 条目数据超出文件范围。")
        }
        let compressed = data.subdata(in: start..<(start + compressedSize))
        let output: Data
        switch method {
        case 0:
            output = compressed
        case 8:
            output = try inflate(compressed, windowBits: -MAX_WBITS, maximumOutput: maximumOutput)
        default:
            throw ArchiveError.unsupported("这个 ZIP 使用了当前系统预览暂不支持的压缩方式（\(methodName(method))）。请用 Openzip 打开。")
        }
        guard output.count == Int(record.size) else {
            throw ArchiveError.commandFailed("ZIP 条目解压后的大小与目录不一致。")
        }
        if let expected = record.crc {
            let actual = output.withUnsafeBytes { raw in
                crc32(0, raw.bindMemory(to: Bytef.self).baseAddress, uInt(output.count))
            }
            guard actual == expected else { throw ArchiveError.commandFailed("ZIP 条目校验失败，文件可能已经损坏。") }
        }
        return output
    }

    private static func zipLocalOffset(for record: Record, in data: Data) throws -> Int {
        // The central directory parsed alongside the entries contains the local offset.
        // Reparse only the header metadata and locate the same raw name.
        let directory = try findEOCD(data)
        var cursor = directory.directoryOffset
        let end = cursor + directory.directorySize
        for _ in 0..<directory.entryCount {
            guard cursor + 46 <= end, u32(data, cursor) == 0x02014b50 else { break }
            let size32 = u32(data, cursor + 20)
            let uncomp32 = u32(data, cursor + 24)
            let diskStart = u32(data, cursor + 34)
            let nameLength = Int(u16(data, cursor + 28))
            let extraLength = Int(u16(data, cursor + 30))
            let commentLength = Int(u16(data, cursor + 32))
            let nameStart = cursor + 46
            let extraStart = nameStart + nameLength
            let next = extraStart + extraLength + commentLength
            guard next <= end else { break }
            let rawName = decodeName(data.subdata(in: nameStart..<extraStart), utf8Flag: (u16(data, cursor + 8) & 0x0800) != 0)
            if rawName == record.rawPath {
                var localOffset = UInt64(u32(data, cursor + 42))
                if localOffset == 0xffffffff || size32 == 0xffffffff || uncomp32 == 0xffffffff || diskStart == 0xffff {
                    var p = extraStart
                    let extraEnd = extraStart + extraLength
                    while p + 4 <= extraEnd {
                        let fieldID = u16(data, p)
                        let fieldSize = Int(u16(data, p + 2))
                        let valueStart = p + 4
                        let valueEnd = valueStart + fieldSize
                        guard valueEnd <= extraEnd else { break }
                        if fieldID == 0x0001 {
                            var q = valueStart
                            if uncomp32 == 0xffffffff { q += min(8, max(0, valueEnd - q)) }
                            if size32 == 0xffffffff { q += min(8, max(0, valueEnd - q)) }
                            if localOffset == 0xffffffff, q + 8 <= valueEnd { localOffset = u64(data, q) }
                            break
                        }
                        p = valueEnd
                    }
                }
                guard localOffset <= UInt64(Int.max) else { throw ArchiveError.commandFailed("ZIP 条目位置超出支持范围。") }
                return Int(localOffset)
            }
            cursor = next
        }
        throw ArchiveError.commandFailed("没有找到 ZIP 条目的本地文件头。")
    }

    // MARK: - TAR and Gzip

    private static func tarRecords(_ data: Data) throws -> [Record] {
        var records: [Record] = []
        var offset = 0
        var pendingPath: String?
        var gnuPath: String?
        while offset + 512 <= data.count {
            let header = data.subdata(in: offset..<(offset + 512))
            if header.allSatisfy({ $0 == 0 }) { break }
            let rawName = cString(header, start: 0, length: 100)
            let sizeField = header.subdata(in: 124..<136)
            let size = tarNumber(sizeField)
            let mtime = tarNumber(header.subdata(in: 136..<148))
            let type = UInt8(header[156])
            let dataStart = offset + 512
            guard size <= UInt64(Int.max), dataStart <= data.count else {
                throw ArchiveError.commandFailed("TAR 条目大小不正确。")
            }
            let length = Int(size)
            guard dataStart + length <= data.count else {
                throw ArchiveError.commandFailed("TAR 文件内容不完整。")
            }
            let payload = data.subdata(in: dataStart..<(dataStart + length))
            let padded = ((length + 511) / 512) * 512
            offset = dataStart + padded

            if type == 0x78 || type == 0x67 { // x, g: PAX headers
                if type == 0x78 { pendingPath = paxPath(payload) ?? pendingPath }
                continue
            }
            if type == 0x4c { // L: GNU long name
                gnuPath = String(data: payload, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                continue
            }

            let prefix = cString(header, start: 345, length: 155)
            var rawPath = rawName
            if !prefix.isEmpty { rawPath = prefix + "/" + rawName }
            if let override = pendingPath ?? gnuPath, !override.isEmpty { rawPath = override }
            pendingPath = nil
            gnuPath = nil
            guard let normalized = normalizePath(rawPath) else { continue }
            let isDirectory = type == 0x35 || rawPath.hasSuffix("/")
            let isSymlink = type == 0x32 || type == 0x31
            let safePath = normalized.unsafe ? "unsafe:" + rawPath : normalized.path
            let entryName = normalized.unsafe ? rawPath : (normalized.path as NSString).lastPathComponent
            let method: String
            if type == 0x35 { method = "Folder" }
            else if isSymlink { method = "Link" }
            else { method = "Tar" }
            records.append(Record(
                path: safePath,
                rawPath: rawPath,
                name: entryName,
                isDirectory: isDirectory,
                size: isDirectory ? 0 : size,
                packedSize: nil,
                modified: mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(mtime)) : nil,
                crc: nil,
                method: method,
                encrypted: false,
                isUnsafe: normalized.unsafe,
                dataOffset: isDirectory || isSymlink ? nil : dataStart,
                compressedSize: isDirectory || isSymlink ? nil : length,
                methodID: nil,
                flags: nil,
                isSymlink: isSymlink
            ))
        }
        return records
    }

    private static func paxPath(_ payload: Data) -> String? {
        guard let text = String(data: payload, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let space = line.firstIndex(of: " "), let equals = line.firstIndex(of: "="), space < equals else { continue }
            let key = line[line.index(after: space)..<equals]
            if key == "path" { return String(line[line.index(after: equals)...]) }
        }
        return nil
    }

    private static func tarNumber(_ bytes: Data) -> UInt64 {
        guard let first = bytes.first else { return 0 }
        if first & 0x80 != 0 {
            var value: UInt64 = UInt64(first & 0x7f)
            for byte in bytes.dropFirst() { value = (value << 8) | UInt64(byte) }
            return value
        }
        let text = String(bytes: bytes, encoding: .ascii) ?? ""
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " \0"))
        return UInt64(trimmed, radix: 8) ?? 0
    }

    private static func cString(_ data: Data, start: Int, length: Int) -> String {
        let slice = data.subdata(in: start..<(start + length))
        let bytes = Data(slice.prefix { $0 != 0 })
        return ArchiveNameCodec.decodeDeclaredName(bytes, utf8Flag: false)
    }

    private static func inflateGzip(_ input: Data, maximumOutput: Int) throws -> Data {
        try inflate(input, windowBits: MAX_WBITS + 16, maximumOutput: maximumOutput)
    }

    private static func inflate(_ input: Data, windowBits: Int32, maximumOutput: Int) throws -> Data {
        guard !input.isEmpty else { return Data() }
        return try input.withUnsafeBytes { rawInput in
            var stream = z_stream()
            stream.next_in = UnsafeMutablePointer(mutating: rawInput.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(input.count)
            let initResult = inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
            guard initResult == Z_OK else {
                throw ArchiveError.commandFailed("无法初始化压缩数据解码器。")
            }
            defer { inflateEnd(&stream) }

            var output = Data()
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let producedAndStatus: (Int, Int32) = chunk.withUnsafeMutableBytes { rawOutput in
                    stream.next_out = rawOutput.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(rawOutput.count)
                    let result = zlib.inflate(&stream, Z_NO_FLUSH)
                    return (Int(stream.avail_out), result)
                }
                let produced = chunk.count - producedAndStatus.0
                let status = producedAndStatus.1
                if produced > 0 {
                    guard output.count + produced <= maximumOutput else {
                        throw ArchiveError.previewTooLarge("压缩内容展开后超过当前快速预览的大小限制。请用 Openzip 打开。")
                    }
                    output.append(contentsOf: chunk.prefix(produced))
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK {
                    throw ArchiveError.commandFailed("压缩数据无法解码，文件可能已经损坏。")
                }
                if produced == 0 && stream.avail_in == 0 {
                    throw ArchiveError.commandFailed("压缩数据提前结束。")
                }
            }
            return output
        }
    }

    // MARK: - Common

    private static func makeEntries(_ records: [Record]) -> [ArchiveEntry] {
        var byPath: [String: ArchiveEntry] = [:]
        for record in records where byPath[record.path] == nil {
            byPath[record.path] = ArchiveEntry(
                path: record.path,
                rawPath: record.rawPath,
                name: record.name,
                parentPath: record.isUnsafe ? "" : nil,
                isDirectory: record.isDirectory,
                size: record.size,
                packedSize: record.packedSize,
                modified: record.modified,
                crc: record.crc.map { String(format: "%08X", $0) },
                method: record.method,
                encrypted: record.encrypted,
                isUnsafe: record.isUnsafe
            )
        }
        for entry in byPath.values.filter({ !$0.isUnsafe }) {
            let components = entry.path.split(separator: "/").map(String.init)
            guard components.count > 1 else { continue }
            var parent = ""
            for component in components.dropLast() {
                parent = parent.isEmpty ? component : parent + "/" + component
                if byPath[parent] == nil {
                    byPath[parent] = ArchiveEntry(
                        path: parent,
                        rawPath: parent,
                        name: component,
                        parentPath: (parent as NSString).deletingLastPathComponent,
                        isDirectory: true,
                        isSynthetic: true
                    )
                }
            }
        }
        return byPath.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func normalizePath(_ raw: String) -> (path: String, unsafe: Bool)? {
        let replaced = raw.replacingOccurrences(of: "\\", with: "/")
        var unsafe = replaced.hasPrefix("/")
        var components: [String] = []
        for part in replaced.split(separator: "/", omittingEmptySubsequences: true) {
            let component = String(part)
            if component == "." { continue }
            if component == ".." { unsafe = true; components.append(component); continue }
            if components.isEmpty, component.count >= 2, component.dropLast().allSatisfy({ $0.isLetter }), component.hasSuffix(":") {
                unsafe = true
            }
            components.append(component)
        }
        guard !components.isEmpty else { return nil }
        return (components.joined(separator: "/"), unsafe)
    }

    private static func decodeName(_ data: Data, utf8Flag: Bool) -> String {
        ArchiveNameCodec.decodeDeclaredName(data, utf8Flag: utf8Flag)
    }

    private static func methodName(_ method: UInt16) -> String {
        switch method {
        case 0: return "Store"
        case 8: return "Deflate"
        case 12: return "BZip2"
        case 14: return "LZMA"
        case 93: return "Zstandard"
        case 99: return "AES"
        default: return "Method \(method)"
        }
    }

    private static func dosDate(_ date: UInt16, time: UInt16) -> Date? {
        let year = 1980 + Int((date >> 9) & 0x7f)
        let month = Int((date >> 5) & 0x0f)
        let day = Int(date & 0x1f)
        let hour = Int((time >> 11) & 0x1f)
        let minute = Int((time >> 5) & 0x3f)
        let second = Int(time & 0x1f) * 2
        guard month >= 1, month <= 12, day >= 1, day <= 31 else { return nil }
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .current
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return components.date
    }

    private static func mappedData(_ url: URL) throws -> Data {
        do { return try Data(contentsOf: url, options: .mappedIfSafe) }
        catch { throw ArchiveError.commandFailed("无法读取这个压缩包，文件可能已经移动或没有读取权限。") }
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func u64(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        var value: UInt64 = 0
        for index in 0..<8 { value |= UInt64(data[offset + index]) << UInt64(index * 8) }
        return value
    }

    private static func writePreview(_ data: Data, name: String) throws -> FilePreviewArtifact {
        let fileManager = FileManager.default
        let caches = try fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let root = caches.appendingPathComponent("local.david.openzip/Previews", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let safeName = (name as NSString).lastPathComponent
        let fileURL = directory.appendingPathComponent(safeName.isEmpty ? "preview" : safeName)
        do {
            try data.write(to: fileURL, options: .atomic)
            return FilePreviewArtifact(fileURL: fileURL, directory: directory)
        } catch {
            try? fileManager.removeItem(at: directory)
            throw ArchiveError.commandFailed("无法准备预览文件：\(error.localizedDescription)")
        }
    }
}
