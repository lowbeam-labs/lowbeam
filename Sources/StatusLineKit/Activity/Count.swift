/// How far something is, in the words of Claude, such as "7 of 12 findings".
struct Count: Codable, Equatable {
    /// Seconds since 1970.
    var time: Double
    var done: Int
    var total: Int
    /// The word behind the numbers, or nothing.
    var noun: String

    /// All that some texts say in this way, with the times when they were said.
    static func all(in texts: [(time: Double, text: String)]) -> [Count] {
        // It takes longer to make the pattern than to use it, and that again longer than to look for a number.
        let pattern =
            /(\d[\d,]*)(?:\s(?:out\s)?of\s(?:the\s|all\s)?|\s?\/\s?)(\d[\d,]*)(?![\/:.,]?\d|\s?%)(?:\s([A-Za-z-]+))?/
        var counts: [Count] = []
        for (time, text) in texts {
            // Claude likes to make numbers bold.
            let text = String(decoding: text.utf8.filter { $0 != UInt8(ascii: "*") }, as: UTF8.self)
            var place = text.startIndex
            while let start = text.utf8[place...].firstIndex(where: \.isDigit) {
                place = text.utf8[start...].firstIndex { !$0.isDigit && $0 != UInt8(ascii: ",") } ?? text.endIndex
                guard let next = text.utf8[place...].first(where: { !$0.canBeSpace }), "/o".utf8.contains(next),
                    text[..<start].last.map({ !$0.isNumber && !".,/:$€-".contains($0) }) ?? true,
                    let match = text[start...].prefixMatch(of: pattern)
                else { continue }
                place = match.range.upperBound
                let numbers = [match.1, match.2].compactMap { Int($0.replacing(",", with: "")) }
                guard numbers.count == 2, numbers[1] > 1, numbers[0] <= numbers[1] else { continue }
                let noun = match.3.map { $0.lowercased() } ?? ""
                counts.append(Count(time: time, done: numbers[0], total: numbers[1], noun: noun))
            }
        }
        return counts
    }
}

extension UInt8 {
    fileprivate var isDigit: Bool { UInt8(ascii: "0")...UInt8(ascii: "9") ~= self }
    /// Beyond ASCII, there are more kinds of space than anybody wants to list here.
    fileprivate var canBeSpace: Bool { self <= UInt8(ascii: " ") || self >= 0x80 }
}

/// What all of the work at hand comes to, such as 5,678 files.
struct Goal: Codable, Equatable {
    private static let columns = 20

    var total: Int
    /// The word behind the numbers where Claude has said it.
    var noun: String
    /// What is counted, in the words that are shown. It can be empty.
    var unit: String

    /// `quote` is where Claude has said how far all of the work is. Nil when it stands in none of the messages.
    init?(quote: String, unit: String, messages: [String]) {
        let quote = Self.plain(quote)
        guard !quote.isEmpty, messages.contains(where: { Self.plain($0).contains(quote) }),
            let count = Count.all(in: [(0, quote)]).first
        else { return nil }
        total = count.total
        noun = count.noun
        self.unit = Self.plain(unit).abridged(to: Self.columns)
    }

    private static func plain(_ text: String) -> String {
        text.replacing("*", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether a count is about this. Twelve tests are not twelve findings.
    func fits(_ count: Count) -> Bool {
        count.total == total && (count.noun.isEmpty || noun.isEmpty || count.noun == noun)
    }
}
