import Foundation
import xlocale

extension StringProtocol {
    /// The text without its escape sequences.
    var shown: String {
        let parts = String(self).unicodeScalars.split(separator: "\u{1B}", omittingEmptySubsequences: false)
        let texts = parts.dropFirst().map { part in
            let end: Unicode.Scalar = part.first == "]" ? "\u{7}" : "m"
            return String(part.drop { $0 != end }.dropFirst())
        }
        return String(parts[0]) + texts.joined()
    }

    /// The terminal columns the text takes, as the system counts them: an answer to hold the package's own against.
    var columnsShown: Int {
        let previous = uselocale(unicodeLocale)
        defer { uselocale(previous) }
        return shown.unicodeScalars.reduce(0) { $0 + Int(wcwidth(wchar_t($1.value))) }
    }
}

/// Never freed or changed.
private nonisolated(unsafe) let unicodeLocale = newlocale(LC_CTYPE_MASK, "en_US.UTF-8", nil)
