import Foundation

extension Data {
    /// What a file says in which this program keeps something, or nil when it is damaged. A disk, or somebody, can have
    /// put anything in there. So one with a number that cannot be true counts as damaged, too, and no sum is ever too
    /// large.
    func kept<Value: Decodable>(as type: Value.Type = Value.self) -> Value? {
        hasImpossibleNumber ? nil : try? JSONDecoder().decode(type, from: self)
    }

    /// Whether there is a number of 10^15 or more in this JSON, which none that is kept anywhere comes near.
    private var hasImpossibleNumber: Bool {
        /// How many digits of a number there were so far. Nil behind its point.
        var digits: Int? = 0
        var (isText, isEscaped, isPower) = (false, false, false)
        for byte in self {
            switch byte {
            case _ where isText:
                if !isEscaped, byte == UInt8(ascii: "\"") { isText = false }
                isEscaped = !isEscaped && byte == UInt8(ascii: "\\")
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                // The smallest ones are written with a power, too, but that is below zero.
                if isPower { return true }
                digits = digits.map { $0 + 1 }
                if digits ?? 0 > 15 { return true }
            case UInt8(ascii: "."): digits = nil
            case UInt8(ascii: "e"), UInt8(ascii: "E"): isPower = true
            case UInt8(ascii: "+"): break
            default:
                (digits, isPower) = (0, false)
                isText = byte == UInt8(ascii: "\"")
            }
        }
        return false
    }
}
