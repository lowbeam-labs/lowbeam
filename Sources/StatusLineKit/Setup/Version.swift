/// Which version of this program this is. A release has the same number.
package enum Version {
    package static let current = "1.0.0"

    /// Whether one such as 2.1.356 is this one or a later one.
    static func isAtLeast(_ oldest: String, _ version: String) -> Bool {
        let numbers = [version, oldest].map { $0.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 } }
        return !numbers[0].lexicographicallyPrecedes(numbers[1])
    }
}
