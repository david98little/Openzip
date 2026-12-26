import Foundation

public enum ArchiveUpdateAction: Sendable {
    case add([URL])
    case remove([ArchiveEntry])
}

public enum ArchiveService {
    private struct ProcessResult {
        let status: Int32
        let stdout: Data
        let stderr: Data
        let output: String
    }

    private final class LockedData: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Data()

        func set(_ data: Data) {
            lock.lock()
            value = data
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    // MARK: - Engine discovery

    public static func engineURL() throws -> URL {
        let fileManager = FileManager.default
        var candidates: [URL] = []

        if let override = ProcessInfo.processInfo.environment["ARCHIVEDESK_7ZZ"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("7zz"))
            candidates.append(resourceURL.appendingPathComponent("Vendor/7zz"))
        }

        if let executableURL = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            let directory = executableURL.deletingLastPathComponent()
            candidates.append(directory.appendingPathComponent("../Resources/7zz").standardizedFileURL)
            candidates.append(directory.appendingPathComponent("../Vendor/7zz").standardizedFileURL)
            candidates.append(directory.appendingPathComponent("7zz"))
        }

        let current = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
        candidates.append(current.appendingPathComponent("Vendor/7zz"))
        candidates.append(current.appendingPathComponent("../vendor/7zip/7zz").standardizedFileURL)
        candidates.append(current.appendingPathComponent("/opt/homebrew/bin/7zz"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/7zz"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/7z"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/7zz"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/7z"))

        if let found = candidates.first(where: { fileManager.isExecutableFile(atPath: $0.path) }) {
            return found
        }
        throw ArchiveError.missingEngine
    }

    // MARK: - Process execution

    private static func runEngine(_ arguments: [String], handle: ArchiveProcessHandle?) throws -> ProcessResult {
        let engine = try engineURL()
        let process = Process()
        process.executableURL = engine
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let outputBox = LockedData()
        let errorBox = LockedData()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outputBox.set(outputPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errorBox.set(errorPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        do {
            try process.run()
        } catch {
            throw ArchiveError.commandFailed("无法启动内置处理引擎：\(error.localizedDescription)")
        }
        handle?.install(process)

        group.wait()
        process.waitUntilExit()

        let stdout = outputBox.get()
        let stderr = errorBox.get()
        let stdoutText = String(data: stdout, encoding: .utf8) ?? String(decoding: stdout, as: UTF8.self)
        let stderrText = String(data: stderr, encoding: .utf8) ?? String(decoding: stderr, as: UTF8.self)
        var combined = stdoutText
        if !stderrText.isEmpty {
            if !combined.isEmpty && !combined.hasSuffix("\n") { combined += "\n" }
            combined += stderrText
        }
        return ProcessResult(status: process.terminationStatus, stdout: stdout, stderr: stderr, output: combined)
    }

    private static func validate(_ result: ProcessResult, password: String?, handle: ArchiveProcessHandle?) throws {
        if result.status == 0 && handle?.isCancellationRequested != true {
            return
        }
        if handle?.isCancellationRequested == true || result.status == 15 {
            throw ArchiveError.cancelled
        }

        let lower = result.output.lowercased()
        if lower.contains("wrong password")
            || lower.contains("can not open encrypted archive")
            || lower.contains("enter password")
            || lower.contains("data error in encrypted file") {
            throw (password?.isEmpty == false) ? ArchiveError.wrongPassword : ArchiveError.passwordRequired
        }
        if lower.contains("can not open the file as archive") || lower.contains("is not archive") {
            throw ArchiveError.commandFailed("这个文件无法作为压缩包打开，可能格式不受支持，或者文件已经损坏。")
        }
        if lower.contains("no space left on device") {
            throw ArchiveError.commandFailed("磁盘空间不足，请释放空间后再试。")
        }
        if lower.contains("permission denied") || lower.contains("access is denied") {
            throw ArchiveError.commandFailed("没有读取或写入这个位置的权限，请检查文件权限后再试。")
        }
        if lower.contains("e_invalidarg") && password?.isEmpty == false {
            throw ArchiveError.unsupported("内置引擎暂不能处理包含中文等非英文字符的密码。请改用英文字母、数字和符号组成的密码。")
        }

        throw ArchiveError.commandFailed(cleanError(result.output))
    }

    private static func cleanError(_ output: String) -> String {
        let lines = output
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("%") }
        let selected = lines.suffix(5).joined(separator: " ")
        if selected.isEmpty { return "处理没有完成，请确认文件可用后再试。" }
        return "处理没有完成：\(selected)"
    }

    // MARK: - Listing

    public static func listArchive(
        at url: URL,
        password: String? = nil,
        handle: ArchiveProcessHandle? = nil
    ) throws -> ArchiveListing {
        let kind = ArchiveKind.detect(from: url)
        let effectivePassword = normalized(password)

        if kind.isCompressedTar {
            let cacheRoot = FileManager.default.temporaryDirectory
                .appendingPathComponent("ArchiveDesk/ListCache", isDirectory: true)
            try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
            let staging = cacheRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }

            let args = ["x", "-y", "-bd", "-sccUTF-8", "-o\(staging.path)", "--", url.path]
            let result = try runEngine(args, handle: handle)
            try validate(result, password: effectivePassword, handle: handle)

            let children = try FileManager.default.contentsOfDirectory(
                at: staging,
                includingPropertiesForKeys: nil,
                options: []
            )
            guard let innerTar = children.first(where: { $0.pathExtension.lowercased() == "tar" }) else {
                throw ArchiveError.commandFailed("这个压缩文件里没有找到可浏览的 TAR 目录。")
            }
            let entries = try listDirect(innerTar, password: nil, handle: handle)
            return ArchiveListing(url: url, kind: kind, entries: entries)
        }

        let entries = try listDirect(url, password: effectivePassword, handle: handle)
        return ArchiveListing(url: url, kind: kind, entries: entries)
    }

    private static func listDirect(
        _ url: URL,
        password: String?,
        handle: ArchiveProcessHandle?
    ) throws -> [ArchiveEntry] {
        var args = ["l", "-slt", "-ba", "-sccUTF-8"]
        if let password { args.append("-p\(password)") }
        args.append(contentsOf: ["--", url.path])

        let result = try runEngine(args, handle: handle)
        try validate(result, password: password, handle: handle)
        return parseListingOutput(result.output)
    }

    public static func parseListingOutput(_ output: String) -> [ArchiveEntry] {
        let normalized = output
            .replacingOccurrences(of: "\r", with: "\n")
        var blocks: [[String: String]] = []
        var current: [String: String]? = nil

        for line in normalized.components(separatedBy: "\n") {
            if line.hasPrefix("Path = ") {
                if let current { blocks.append(current) }
                current = ["Path": String(line.dropFirst("Path = ".count))]
                continue
            }
            guard current != nil else { continue }
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let block = current { blocks.append(block) }
                current = nil
                continue
            }
            if let separator = line.range(of: " = ") {
                let key = String(line[..<separator.lowerBound])
                let value = String(line[separator.upperBound...])
                current?[key] = value
            }
        }
        if let current { blocks.append(current) }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.timeZone = .current
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var parsed: [ArchiveEntry] = []
        for fields in blocks {
            guard let enginePath = fields["Path"], !enginePath.isEmpty else { continue }
            // Keep the engine's spelling for selectors; people see one decoded name.
            let rawPath = ArchiveNameCodec.canonicalPath(fromEngine: enginePath)
            guard let normalizedPath = normalizePath(rawPath) else { continue }

            let folderMarker = fields["Folder"] == "+"
            let attributes = fields["Attributes"] ?? ""
            let trailingSlash = rawPath.hasSuffix("/") || rawPath.hasSuffix("\\")
            let isDirectory = folderMarker || attributes.trimmingCharacters(in: .whitespaces).hasPrefix("D") || trailingSlash
            let size = UInt64(fields["Size"] ?? "") ?? 0
            let packedSize = UInt64(fields["Packed Size"] ?? "")
            let modified = fields["Modified"].flatMap { dateFormatter.date(from: $0) }
            let encrypted = fields["Encrypted"] == "+"
            let method = fields["Method"].flatMap { $0.isEmpty ? nil : $0 }
            let crc = fields["CRC"].flatMap { $0.isEmpty ? nil : $0 }

            if normalizedPath.unsafe {
                let id = "unsafe:" + rawPath
                parsed.append(ArchiveEntry(
                    path: id,
                    rawPath: enginePath,
                    name: rawPath,
                    parentPath: "",
                    isDirectory: isDirectory,
                    size: size,
                    packedSize: packedSize,
                    modified: modified,
                    crc: crc,
                    method: method,
                    encrypted: encrypted,
                    isUnsafe: true
                ))
                continue
            }

            parsed.append(ArchiveEntry(
                path: normalizedPath.path,
                rawPath: enginePath,
                name: (normalizedPath.path as NSString).lastPathComponent,
                isDirectory: isDirectory,
                size: size,
                packedSize: packedSize,
                modified: modified,
                crc: crc,
                method: method,
                encrypted: encrypted
            ))
        }

        var byPath: [String: ArchiveEntry] = [:]
        for entry in parsed where byPath[entry.path] == nil {
            byPath[entry.path] = entry
        }

        let originals = byPath.values.filter { !$0.isUnsafe }
        var engineAncestors: [String: String] = [:]
        for entry in originals {
            let canonicalParts = entry.path.split(separator: "/").map(String.init)
            let engineParts = entry.rawPath.split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)
                .filter { $0 != "." }
            guard engineParts.count == canonicalParts.count else { continue }
            var canonicalAncestor = ""
            var engineAncestor = ""
            for index in canonicalParts.indices.dropLast() {
                canonicalAncestor = canonicalAncestor.isEmpty ? canonicalParts[index] : canonicalAncestor + "/" + canonicalParts[index]
                engineAncestor = engineAncestor.isEmpty ? engineParts[index] : engineAncestor + "/" + engineParts[index]
                if engineAncestors[canonicalAncestor] == nil {
                    engineAncestors[canonicalAncestor] = engineAncestor
                }
            }
        }
        for entry in originals {
            let components = entry.path.split(separator: "/").map(String.init)
            guard components.count > 1 else { continue }
            var parent = ""
            for component in components.dropLast() {
                parent = parent.isEmpty ? component : parent + "/" + component
                if byPath[parent] == nil {
                    byPath[parent] = ArchiveEntry(
                        path: parent,
                        rawPath: engineAncestors[parent] ?? parent,
                        name: component,
                        parentPath: (parent as NSString).deletingLastPathComponent,
                        isDirectory: true,
                        isSynthetic: true
                    )
                }
            }
        }

        return byPath.values.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    private static func normalizePath(_ raw: String) -> (path: String, unsafe: Bool)? {
        let replaced = raw.replacingOccurrences(of: "\\", with: "/")
        var unsafe = replaced.hasPrefix("/")
        var components: [String] = []
        for part in replaced.split(separator: "/", omittingEmptySubsequences: true) {
            let component = String(part)
            if component == "." { continue }
            if component == ".." {
                unsafe = true
                components.append(component)
                continue
            }
            if components.isEmpty, component.count >= 2, component.dropLast().allSatisfy({ $0.isLetter }), component.hasSuffix(":") {
                unsafe = true
            }
            components.append(component)
        }
        guard !components.isEmpty else { return nil }
        return (components.joined(separator: "/"), unsafe)
    }

    // MARK: - Extraction

    public static func extract(
        _ listing: ArchiveListing,
        entries selectedEntries: [ArchiveEntry]? = nil,
        to destination: URL,
        password: String? = nil,
        handle: ArchiveProcessHandle? = nil
    ) throws -> ExtractionResult {
        let fileManager = FileManager.default
        let destination = destination.standardizedFileURL
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        let selection: [ArchiveEntry]?
        if let selectedEntries {
            let cleaned = normalizeSelection(selectedEntries)
            guard !cleaned.contains(where: { $0.isUnsafe }) else { throw ArchiveError.unsafeEntries }
            selection = cleaned
        } else {
            if listing.hasUnsafeEntries { throw ArchiveError.unsafeEntries }
            selection = nil
        }

        let staging = destination.appendingPathComponent(".ArchiveDesk-\(UUID().uuidString).partial", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        let useNativeReader = selection?.contains { ArchiveNameCodec.containsEscapedBytes($0.rawPath) } == true
            && NativeArchiveReader.supports(listing.url)
        if useNativeReader, let selection {
            var needsEngineFallback = selection.contains(where: { $0.encrypted })
            if !needsEngineFallback {
                do {
                    try NativeArchiveReader.extract(listing, entries: selection, to: staging)
                } catch {
                    try? fileManager.removeItem(at: staging)
                    try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
                    needsEngineFallback = true
                }
            }
            if needsEngineFallback {
                // The engine cannot match escaped names as selectors, so unpack
                // the archive privately and keep only the requested entries.
                let fallback = destination.appendingPathComponent(".ArchiveDesk-\(UUID().uuidString).fallback", isDirectory: true)
                try fileManager.createDirectory(at: fallback, withIntermediateDirectories: true)
                defer { try? fileManager.removeItem(at: fallback) }
                try extractAllWithEngine(listing, to: fallback, password: password, handle: handle)
                for entry in selection {
                    let source = fallback.appendingPathComponent(entry.path).standardizedFileURL
                    let target = staging.appendingPathComponent(entry.path).standardizedFileURL
                    guard source.path.hasPrefix(fallback.standardizedFileURL.path + "/"),
                          target.path.hasPrefix(staging.standardizedFileURL.path + "/"),
                          fileManager.fileExists(atPath: source.path) else {
                        throw ArchiveError.commandFailed("解压完成，但没有找到“\(entry.name)”。压缩包目录可能不完整。")
                    }
                    try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    do {
                        try fileManager.moveItem(at: source, to: target)
                    } catch {
                        try fileManager.copyItem(at: source, to: target)
                    }
                }
            }
        } else {
            let effectivePassword = normalized(password)
            let expanded = try expandedArchiveSource(listing.url, kind: listing.kind, password: effectivePassword, handle: handle)
            defer {
                if let cleanup = expanded.cleanupDirectory { try? fileManager.removeItem(at: cleanup) }
            }
            var args = ["x", "-y", "-bd", "-bsp1", "-sccUTF-8", "-o\(staging.path)"]
            if let effectivePassword { args.append("-p\(effectivePassword)") }
            if selection != nil { args.append("-spd") }
            args.append(contentsOf: ["--", expanded.url.path])
            if let selection {
                args.append(contentsOf: selection.map(extractArgument))
            }

            let result = try runEngine(args, handle: handle)
            try validate(result, password: effectivePassword, handle: handle)
            try restoreExtractedNames(in: staging)
        }

        var moved: [URL] = []
        if let selection {
            for entry in selection {
                let staged = staging.appendingPathComponent(entry.path).standardizedFileURL
                guard staged.path.hasPrefix(staging.standardizedFileURL.path + "/"), fileManager.fileExists(atPath: staged.path) else {
                    throw ArchiveError.commandFailed("解压完成，但没有找到“\(entry.name)”。压缩包目录可能不完整。")
                }
                let target = uniqueDestination(for: entry.name, in: destination)
                try fileManager.moveItem(at: staged, to: target)
                moved.append(target)
            }
        } else {
            let stagedItems = try fileManager.contentsOfDirectory(
                at: staging,
                includingPropertiesForKeys: nil,
                options: []
            ).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            for item in stagedItems {
                let target = uniqueDestination(for: item.lastPathComponent, in: destination)
                try fileManager.moveItem(at: item, to: target)
                moved.append(target)
            }
        }
        return ExtractionResult(destination: destination, extractedURLs: moved)
    }

    private static func normalizeSelection(_ entries: [ArchiveEntry]) -> [ArchiveEntry] {
        let sorted = entries.sorted {
            if $0.path.count == $1.path.count { return $0.path < $1.path }
            return $0.path.count < $1.path.count
        }
        var result: [ArchiveEntry] = []
        for entry in sorted {
            if result.contains(where: { $0.path == entry.path }) { continue }
            if result.contains(where: { parent in
                parent.isDirectory && entry.path.hasPrefix(parent.path + "/")
            }) { continue }
            result.append(entry)
        }
        return result
    }

    private static func extractArgument(_ entry: ArchiveEntry) -> String {
        var value = entry.rawPath
        while value.count > 1 && (value.hasSuffix("/") || value.hasSuffix("\\")) {
            value.removeLast()
        }
        return value
    }

    private static func extractAllWithEngine(
        _ archive: ArchiveListing,
        to directory: URL,
        password: String?,
        handle: ArchiveProcessHandle?
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let effectivePassword = normalized(password)
        let expanded = try expandedArchiveSource(archive.url, kind: archive.kind, password: effectivePassword, handle: handle)
        defer {
            if let cleanup = expanded.cleanupDirectory { try? fileManager.removeItem(at: cleanup) }
        }
        var args = ["x", "-y", "-bd", "-bsp1", "-sccUTF-8", "-o\(directory.path)"]
        if let effectivePassword { args.append("-p\(effectivePassword)") }
        args.append(contentsOf: ["--", expanded.url.path])
        let result = try runEngine(args, handle: handle)
        try validate(result, password: effectivePassword, handle: handle)
        try restoreExtractedNames(in: directory)
    }

    private static func restoreExtractedNames(in directory: URL) throws {
        let fileManager = FileManager.default
        let children: [URL]
        do {
            children = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            )
        } catch {
            throw ArchiveError.commandFailed("无法读取解压后的临时文件：\(error.localizedDescription)")
        }
        for child in children {
            let originalName = child.lastPathComponent
            let canonicalName = ArchiveNameCodec.canonicalComponent(fromEngine: originalName)
            var restored = child
            if canonicalName != originalName {
                let target = directory.appendingPathComponent(canonicalName)
                guard !canonicalName.isEmpty, canonicalName != ".", canonicalName != "..",
                      !canonicalName.contains("/"), !fileManager.fileExists(atPath: target.path) else {
                    throw ArchiveError.commandFailed("解压后无法安全还原文件名“\(canonicalName)”。")
                }
                do {
                    try fileManager.moveItem(at: child, to: target)
                } catch {
                    throw ArchiveError.commandFailed("无法还原解压后的文件名：\(error.localizedDescription)")
                }
                restored = target
            }
            let values = try? restored.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                if let oldTarget = try? fileManager.destinationOfSymbolicLink(atPath: restored.path) {
                    let newTarget = ArchiveNameCodec.canonicalPath(fromEngine: oldTarget)
                    if newTarget != oldTarget {
                        let replacement = directory.appendingPathComponent(".Openzip-link-\(UUID().uuidString)")
                        do {
                            try fileManager.createSymbolicLink(atPath: replacement.path, withDestinationPath: newTarget)
                            try fileManager.removeItem(at: restored)
                            try fileManager.moveItem(at: replacement, to: restored)
                        } catch {
                            try? fileManager.removeItem(at: replacement)
                            throw ArchiveError.commandFailed("无法更新解压后的符号链接：\(error.localizedDescription)")
                        }
                    }
                }
                continue
            }
            if values?.isDirectory == true {
                try restoreExtractedNames(in: restored)
            }
        }
    }

    private static func uniqueDestination(for name: String, in directory: URL) -> URL {
        let fileManager = FileManager.default
        let initial = directory.appendingPathComponent(name)
        guard fileManager.fileExists(atPath: initial.path) else { return initial }

        let compoundSuffixes = [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.gzip"]
        let lower = name.lowercased()
        var base = name
        var suffix = ""
        if let compound = compoundSuffixes.first(where: { lower.hasSuffix($0) }) {
            base = String(name.dropLast(compound.count))
            suffix = String(name.suffix(compound.count))
        } else {
            let ns = name as NSString
            let ext = ns.pathExtension
            if !ext.isEmpty {
                base = ns.deletingPathExtension
                suffix = "." + ext
            }
        }

        for index in 2...9999 {
            let candidate = directory.appendingPathComponent("\(base) \(index)\(suffix)")
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
        }
        return directory.appendingPathComponent("\(base) \(UUID().uuidString)\(suffix)")
    }

    // MARK: - Creation and editing

    public static func createArchive(
        sources: [URL],
        destination: URL,
        format: CreatedArchiveFormat,
        level: CompressionLevel,
        password: String? = nil,
        volumeMegabytes: Int? = nil,
        excludeMacMetadata: Bool = false,
        handle: ArchiveProcessHandle? = nil
    ) throws {
        let fileManager = FileManager.default
        guard !sources.isEmpty else {
            throw ArchiveError.invalidDestination("请先选择至少一个文件或文件夹。")
        }
        for source in sources where !fileManager.fileExists(atPath: source.path) {
            throw ArchiveError.invalidDestination("找不到“\(source.lastPathComponent)”，它可能已被移动或删除。")
        }

        let destination = destination.standardizedFileURL
        let destinationDirectory = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        let destinationDirectoryPath = destinationDirectory.path
        for source in sources {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let sourcePath = source.standardizedFileURL.path
            if destinationDirectoryPath == sourcePath || destinationDirectoryPath.hasPrefix(sourcePath + "/") {
                throw ArchiveError.destinationInsideSource(source.lastPathComponent)
            }
        }

        let temp = destinationDirectory.appendingPathComponent(".ArchiveDesk-\(UUID().uuidString).partial.\(format.filenameExtension)")
        defer {
            if fileManager.fileExists(atPath: temp.path) { try? fileManager.removeItem(at: temp) }
        }

        let effectivePassword = format.supportsEncryption ? normalized(password) : nil
        if let effectivePassword, effectivePassword.unicodeScalars.contains(where: { !$0.isASCII }) {
            throw ArchiveError.invalidDestination("内置引擎暂不支持包含中文等非英文字符的密码。请改用英文字母、数字和符号。")
        }
        let effectiveVolumes = format.supportsVolumes ? volumeMegabytes : nil
        if format == .tarGzip {
            try createTarGzip(
                sources: sources,
                destinationTemp: temp,
                finalName: destination.lastPathComponent,
                level: level,
                excludeMacMetadata: excludeMacMetadata,
                handle: handle
            )
            guard fileManager.fileExists(atPath: temp.path) else {
                throw ArchiveError.commandFailed("处理结束了，但没有生成压缩包。")
            }
            try publish(temp, to: destination)
            return
        }

        let compressionLevel = format == .tar ? 0 : level.level
        var args = ["a", "-y", "-bd", "-bsp1", "-sccUTF-8", "-mx=\(compressionLevel)"]
        switch format {
        case .zip:
            args.append("-tzip")
        case .sevenZip:
            args.append("-t7z")
        case .tar:
            args.append("-ttar")
        case .tarGzip:
            break
        }
        if let effectivePassword {
            args.append("-p\(effectivePassword)")
            if format == .zip { args.append("-mem=AES256") }
            if format == .sevenZip { args.append("-mhe=on") }
        }
        if let effectiveVolumes, effectiveVolumes > 0 {
            args.append("-v\(effectiveVolumes)m")
        }
        if excludeMacMetadata {
            args.append(contentsOf: ArchiveMetadataPolicy.excludedPatterns.map { "-xr!\($0)" })
        }
        args.append(contentsOf: ["--", temp.path])
        args.append(contentsOf: sources.map(\.path))

        let result = try runEngine(args, handle: handle)
        try validate(result, password: effectivePassword, handle: handle)
        guard fileManager.fileExists(atPath: temp.path) || findFirstVolume(beside: temp) != nil else {
            throw ArchiveError.commandFailed("处理结束了，但没有生成压缩包。")
        }

        if effectiveVolumes == nil {
            try publish(temp, to: destination)
        } else {
            guard findFirstVolume(beside: temp) != nil else {
                throw ArchiveError.commandFailed("处理结束了，但没有生成分卷文件。")
            }
            try publishVolumes(tempPrefix: temp.lastPathComponent, baseName: destination.lastPathComponent, destinationDirectory: destinationDirectory)
        }
    }

    private static func createTarGzip(
        sources: [URL],
        destinationTemp: URL,
        finalName: String,
        level: CompressionLevel,
        excludeMacMetadata: Bool,
        handle: ArchiveProcessHandle?
    ) throws {
        let fileManager = FileManager.default
        let buildDirectory = destinationTemp.deletingLastPathComponent()
            .appendingPathComponent(".ArchiveDesk-\(UUID().uuidString).build", isDirectory: true)
        try fileManager.createDirectory(at: buildDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: buildDirectory) }

        var stem = finalName
        if stem.lowercased().hasSuffix(".tar.gz") {
            stem = String(stem.dropLast(".tar.gz".count))
        } else if stem.lowercased().hasSuffix(".tgz") {
            stem = String(stem.dropLast(".tgz".count))
        }
        let innerTarName = (stem.isEmpty ? "archive" : stem) + ".tar"
        let innerTar = buildDirectory.appendingPathComponent(innerTarName)

        var tarArgs = ["a", "-y", "-bd", "-bsp1", "-sccUTF-8", "-ttar", "-mx=\(level.level)"]
        if excludeMacMetadata {
            tarArgs.append(contentsOf: ArchiveMetadataPolicy.excludedPatterns.map { "-xr!\($0)" })
        }
        tarArgs.append(contentsOf: ["--", innerTar.path])
        tarArgs.append(contentsOf: sources.map(\.path))
        let tarResult = try runEngine(tarArgs, handle: handle)
        try validate(tarResult, password: nil, handle: handle)

        let gzipArgs = [
            "a", "-y", "-bd", "-bsp1", "-sccUTF-8", "-tgzip", "-mx=\(max(1, level.level))",
            "--", destinationTemp.path, innerTar.path
        ]
        let gzipResult = try runEngine(gzipArgs, handle: handle)
        try validate(gzipResult, password: nil, handle: handle)
    }

    private static func findFirstVolume(beside temp: URL) -> URL? {
        let directory = temp.deletingLastPathComponent()
        let prefix = temp.lastPathComponent + "."
        return try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .first
    }

    private static func publishVolumes(tempPrefix: String, baseName: String, destinationDirectory: URL) throws {
        let fileManager = FileManager.default
        let siblings = try fileManager.contentsOfDirectory(at: destinationDirectory, includingPropertiesForKeys: nil, options: [])
            .filter { $0.lastPathComponent.hasPrefix(tempPrefix + ".") }
        for volume in siblings {
            let number = String(volume.lastPathComponent.dropFirst(tempPrefix.count + 1))
            let target = destinationDirectory.appendingPathComponent("\(baseName).\(number)")
            if fileManager.fileExists(atPath: target.path) { try fileManager.removeItem(at: target) }
            try fileManager.moveItem(at: volume, to: target)
        }
    }

    public static func updateArchive(
        at url: URL,
        action: ArchiveUpdateAction,
        password: String? = nil,
        handle: ArchiveProcessHandle? = nil
    ) throws {
        let fileManager = FileManager.default
        let ext = url.pathExtension.lowercased()
        guard ext == "zip" || ext == "7z" else {
            throw ArchiveError.unsupported("这个版本可以先直接编辑 ZIP 和 7Z，其他格式保持只读。")
        }

        let directory = url.deletingLastPathComponent()
        let temp = directory.appendingPathComponent(".ArchiveDesk-\(UUID().uuidString).edit.\(ext)")
        try fileManager.copyItem(at: url, to: temp)
        defer {
            if fileManager.fileExists(atPath: temp.path) { try? fileManager.removeItem(at: temp) }
        }

        let effectivePassword = normalized(password)
        if let effectivePassword, effectivePassword.unicodeScalars.contains(where: { !$0.isASCII }) {
            throw ArchiveError.unsupported("内置引擎暂不能处理包含中文等非英文字符的密码。请改用英文字母、数字和符号组成的密码。")
        }
        var args: [String]
        switch action {
        case .add(let sources):
            guard !sources.isEmpty else { return }
            for source in sources where !fileManager.fileExists(atPath: source.path) {
                throw ArchiveError.invalidDestination("找不到“\(source.lastPathComponent)”。")
            }
            args = ["a", "-y", "-bd", "-bsp1", "-sccUTF-8", "-mx=5", ext == "zip" ? "-tzip" : "-t7z"]
            if let effectivePassword {
                args.append("-p\(effectivePassword)")
                args.append(ext == "zip" ? "-mem=AES256" : "-mhe=on")
            }
            args.append(contentsOf: ["--", temp.path])
            args.append(contentsOf: sources.map(\.path))
        case .remove(let entries):
            let cleaned = normalizeSelection(entries)
            guard !cleaned.isEmpty else { return }
            guard !cleaned.contains(where: { $0.isUnsafe }) else { throw ArchiveError.unsafeEntries }
            args = ["d", "-y", "-bd", "-bsp1", "-sccUTF-8", "-spd"]
            if let effectivePassword { args.append("-p\(effectivePassword)") }
            args.append(contentsOf: ["--", temp.path])
            args.append(contentsOf: cleaned.map(extractArgument))
        }

        let result = try runEngine(args, handle: handle)
        try validate(result, password: effectivePassword, handle: handle)
        try publish(temp, to: url)
    }

    private static func publish(_ temporary: URL, to destination: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: destination)
        }
    }

    // MARK: - Preview extraction

    public static func preparePreview(
        for entry: ArchiveEntry,
        in archive: ArchiveListing,
        password: String? = nil,
        handle: ArchiveProcessHandle? = nil
    ) throws -> FilePreviewArtifact {
        guard !entry.isDirectory else {
            throw ArchiveError.unsupported("文件夹不能直接预览，请进入文件夹选择一个文件。")
        }
        return try extractArtifact(
            for: entry,
            in: archive,
            password: password,
            handle: handle,
            maximumBytes: 80 * 1024 * 1024,
            oversizeMessage: "这个文件解压后超过 80 MB。解压后可用系统应用打开。",
            usesNestedStaging: false
        )
    }

    /// Extracts a nested archive to a private temporary directory so the main
    /// app can browse it like a folder without changing the outer archive.
    public static func prepareNestedArchive(
        for entry: ArchiveEntry,
        in archive: ArchiveListing,
        password: String? = nil,
        handle: ArchiveProcessHandle? = nil
    ) throws -> FilePreviewArtifact {
        guard !entry.isDirectory else {
            throw ArchiveError.unsupported("请选择一个嵌套压缩包文件。")
        }
        return try extractArtifact(
            for: entry,
            in: archive,
            password: password,
            handle: handle,
            maximumBytes: 2 * 1024 * 1024 * 1024,
            oversizeMessage: "这个嵌套压缩包超过 2 GB，解压后可用主窗口浏览。",
            usesNestedStaging: true
        )
    }

    private static func extractArtifact(
        for entry: ArchiveEntry,
        in archive: ArchiveListing,
        password: String?,
        handle: ArchiveProcessHandle?,
        maximumBytes: UInt64,
        oversizeMessage: String,
        usesNestedStaging: Bool
    ) throws -> FilePreviewArtifact {
        guard !entry.isUnsafe else { throw ArchiveError.unsafeEntries }
        guard entry.size <= maximumBytes else {
            throw ArchiveError.previewTooLarge(oversizeMessage)
        }

        let fileManager = FileManager.default
        let previewRoot: URL
        if usesNestedStaging {
            // Active nested archives must survive "Clear preview cache".
            previewRoot = fileManager.temporaryDirectory
                .appendingPathComponent("OpenzipNested", isDirectory: true)
        } else {
            let caches = try fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            previewRoot = caches.appendingPathComponent("local.david.openzip/Previews", isDirectory: true)
        }
        try fileManager.createDirectory(at: previewRoot, withIntermediateDirectories: true)
        let directory = previewRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var keepDirectory = false
        defer {
            if !keepDirectory { try? fileManager.removeItem(at: directory) }
        }

        let isLegacy = ArchiveNameCodec.containsEscapedBytes(entry.rawPath) && NativeArchiveReader.supports(archive.url)
        if isLegacy {
            if !entry.encrypted {
                do {
                    let native = try NativeArchiveReader.preparePreview(
                        for: entry,
                        in: archive,
                        maximumBytes: Int(clamping: maximumBytes)
                    )
                    defer { try? fileManager.removeItem(at: native.directory) }
                    let destination = directory.appendingPathComponent(entry.name)
                    do {
                        try fileManager.moveItem(at: native.fileURL, to: destination)
                    } catch {
                        try fileManager.copyItem(at: native.fileURL, to: destination)
                    }
                    keepDirectory = true
                    return FilePreviewArtifact(fileURL: destination, directory: directory)
                } catch {
                    // Encrypted entries and compression methods outside the
                    // in-process reader use the complete engine extraction below.
                }
            }
            // The engine cannot match escaped names as selectors; unpack once,
            // restore canonical names, then keep only this artifact's directory.
            try extractAllWithEngine(archive, to: directory, password: password, handle: handle)
            let extracted = directory.appendingPathComponent(entry.path).standardizedFileURL
            guard extracted.path.hasPrefix(directory.standardizedFileURL.path + "/"),
                  fileManager.fileExists(atPath: extracted.path) else {
                throw ArchiveError.commandFailed("没有准备好可预览的副本。")
            }
            let values = try? extracted.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if values?.isSymbolicLink == true {
                throw ArchiveError.unsupported("这个项目是符号链接，为避免访问压缩包以外的内容，暂不预览。")
            }
            guard values?.isDirectory != true else {
                throw ArchiveError.commandFailed("没有准备好可预览的副本。")
            }
            keepDirectory = true
            return FilePreviewArtifact(fileURL: extracted, directory: directory)
        }

        let effectivePassword = normalized(password)
        let expanded = try expandedArchiveSource(archive.url, kind: archive.kind, password: effectivePassword, handle: handle)
        defer {
            if let cleanup = expanded.cleanupDirectory { try? fileManager.removeItem(at: cleanup) }
        }
        var args = ["e", "-y", "-bd", "-sccUTF-8", "-spd", "-o\(directory.path)"]
        if let effectivePassword { args.append("-p\(effectivePassword)") }
        args.append(contentsOf: ["--", expanded.url.path, extractArgument(entry)])
        do {
            let result = try runEngine(args, handle: handle)
            try validate(result, password: effectivePassword, handle: handle)
            try restoreExtractedNames(in: directory)
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }

        let direct = directory.appendingPathComponent(entry.name)
        let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])
        guard let extracted = fileManager.fileExists(atPath: direct.path) ? direct : files.first else {
            try? fileManager.removeItem(at: directory)
            throw ArchiveError.commandFailed("没有准备好可预览的副本。")
        }
        let values = try? extracted.resourceValues(forKeys: [.isSymbolicLinkKey])
        if values?.isSymbolicLink == true {
            try? fileManager.removeItem(at: directory)
            throw ArchiveError.unsupported("这个项目是符号链接，为避免访问压缩包以外的内容，暂不预览。")
        }
        keepDirectory = true
        return FilePreviewArtifact(fileURL: extracted, directory: directory)
    }

    /// Called once during app launch before any preview or nested archive is
    /// active. Runtime previews are never pruned underneath an open window.
    public static func cleanTransientFilesAtLaunch() {
        let fileManager = FileManager.default
        let nestedRoot = fileManager.temporaryDirectory.appendingPathComponent("OpenzipNested", isDirectory: true)
        try? fileManager.removeItem(at: nestedRoot)
        if let caches = try? fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
            let previewRoot = caches.appendingPathComponent("local.david.openzip/Previews", isDirectory: true)
            prunePreviewCache(previewRoot)
        }
    }

    private static func prunePreviewCache(_ root: URL) {
        let fileManager = FileManager.default
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        guard let children = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: []
        ) else { return }
        for child in children {
            let date = (try? child.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if date < cutoff { try? fileManager.removeItem(at: child) }
        }
    }

    private static func normalized(_ password: String?) -> String? {
        guard let password, !password.isEmpty else { return nil }
        return password
    }

    private struct ExpandedArchive {
        let url: URL
        let cleanupDirectory: URL?
    }

    private static func expandedArchiveSource(
        _ url: URL,
        kind: ArchiveKind,
        password: String?,
        handle: ArchiveProcessHandle?
    ) throws -> ExpandedArchive {
        guard kind.isCompressedTar else { return ExpandedArchive(url: url, cleanupDirectory: nil) }
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("ArchiveDesk/ExpandCache", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            let args = ["x", "-y", "-bd", "-sccUTF-8", "-o\(directory.path)", "--", url.path]
            let result = try runEngine(args, handle: handle)
            try validate(result, password: password, handle: handle)
            let children = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])
            guard let innerTar = children.first(where: { $0.pathExtension.lowercased() == "tar" }) else {
                throw ArchiveError.commandFailed("这个压缩文件里没有找到可浏览的 TAR 目录。")
            }
            return ExpandedArchive(url: innerTar, cleanupDirectory: directory)
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }
}
