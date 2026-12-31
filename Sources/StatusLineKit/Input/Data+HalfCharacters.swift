import Foundation

extension Data {
    /// JSON without half characters. A program in JavaScript that cuts a text can leave one half of an emoji, written
    /// as "\ud83d" alone. Foundation then reads nothing of the whole document, so each half becomes the sign for an
    /// unreadable character.
    func replacingHalfCharacters() -> Data {
        var bytes = [UInt8](self)
        var index = 0
        while index < bytes.count {
            if bytes[index] != UInt8(ascii: "\\") {
                index += 1
            } else if let unit = Self.codeUnit(at: index, in: bytes) {
                let next = Self.codeUnit(at: index + 6, in: bytes)
                if UTF16.isLeadSurrogate(unit), let next, UTF16.isTrailSurrogate(next) {
                    index += 12
                } else {
                    if UTF16.isSurrogate(unit) { bytes.replaceSubrange(index..<index + 6, with: #"\ufffd"#.utf8) }
                    index += 6
                }
            } else {
                // Another escape, such as \\ or \n, whose second character starts nothing.
                index += 2
            }
        }
        return Data(bytes)
    }

    /// The number in an escape such as \u00e9, or nil when there is none at this place.
    private static func codeUnit(at index: Int, in bytes: [UInt8]) -> UInt16? {
        guard index + 6 <= bytes.count, bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u")
        else { return nil }
        let digits = bytes[index + 2..<index + 6]
        guard digits.allSatisfy({ Character(UnicodeScalar($0)).isHexDigit }) else { return nil }
        return UInt16(String(decoding: digits, as: UTF8.self), radix: 16)
    }
}
