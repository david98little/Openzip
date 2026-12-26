import CoreFoundation
import Foundation

/// One filename policy for the in-process reader and the bundled engine.
/// Legacy ZIPs often carry GBK bytes without the UTF-8 flag; the engine prints
/// bytes it cannot parse as UTF-8 in the private-use range U+EF80…U+EFFF.
enum ArchiveNameCodec {
    static func decodeDeclaredName(_ data: Data, utf8Flag: Bool) -> String {
        if utf8Flag, let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .utf8) { return text }
        let gb = decode(data, encoding: .GB_18030_2000)
        let dos = decode(data, encoding: .dosLatinUS)
        if let dos, isPlausibleDOSName(dos) { return dos }
        if let gb { return gb }
        if let dos { return dos }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    /// ZIP's historical default is CP437. Many DOS-era German/French names
    /// happen to be valid two-byte GB18030 sequences, so prefer CP437 unless
    /// its box-drawing symbols reveal misinterpreted Chinese bytes.
    private static func isPlausibleDOSName(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            if scalar.value < 0x80 { return scalar.value >= 0x20 && scalar.value != 0x7F }
            guard scalar.value <= 0x024F else { return false }
            return scalar.properties.isAlphabetic
                || CharacterSet.punctuationCharacters.contains(scalar)
                || CharacterSet.symbols.contains(scalar)
                || scalar.value == 0x00A0
        }
    }

    static func containsEscapedBytes(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isEscapedByte)
    }

    static func canonicalComponent(fromEngine text: String) -> String {
        guard containsEscapedBytes(text) else { return text }
        let decoded = decodeDeclaredName(restoreRawBytes(text), utf8Flag: false)
        return decoded.isEmpty ? text : decoded
    }

    static func canonicalPath(fromEngine text: String) -> String {
        guard containsEscapedBytes(text) else { return text }
        return text.split(separator: "/", omittingEmptySubsequences: false)
            .map { canonicalComponent(fromEngine: String($0)) }
            .joined(separator: "/")
    }

    static func restoreRawBytes(_ text: String) -> Data {
        var data = Data()
        for scalar in text.unicodeScalars {
            if isEscapedByte(scalar) {
                data.append(UInt8(scalar.value & 0xFF))
            } else {
                data.append(contentsOf: String(scalar).utf8)
            }
        }
        return data
    }

    private static func isEscapedByte(_ scalar: UnicodeScalar) -> Bool {
        scalar.value >= 0xEF80 && scalar.value <= 0xEFFF
    }

    private static func decode(_ data: Data, encoding: CFStringEncodings) -> String? {
        let nsEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: nsEncoding))
    }
}
