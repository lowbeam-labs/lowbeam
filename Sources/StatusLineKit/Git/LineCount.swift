/// How many lines of text were added and taken away.
struct LineCount: Codable, Equatable {
    var added = 0
    var removed = 0

    var isEmpty: Bool { self == LineCount() }
}

extension LineCount {
    /// From what `git diff-index --numstat` prints: a line for each file, which begins with the two numbers. They are
    /// dashes where a file has no lines, because it is a picture, for example.
    init(numstat output: [UInt8]) {
        for line in output.split(separator: UInt8(ascii: "\n")) {
            let numbers = line.split(separator: UInt8(ascii: "\t"), maxSplits: 2).prefix(2).map {
                Int(String(decoding: $0, as: UTF8.self)) ?? 0
            }
            guard numbers.count == 2 else { continue }
            added += numbers[0]
            removed += numbers[1]
        }
    }
}
