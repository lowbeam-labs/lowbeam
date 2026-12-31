import Foundation

/// What a million tokens of a model cost at Anthropic, in US dollars.
struct ModelPrice: Codable, Equatable {
    /// The way it is written in the ID of the model, such as claude-opus-5-6.
    var model: String
    /// Only for prompts with more tokens than this. Some models cost more then.
    var above: Int
    var input: Double
    /// To put them into the cache for five minutes, and for an hour.
    var shortWrite: Double
    var longWrite: Double
    /// To have them read from there.
    var read: Double

    /// The rows of the official table: https://platform.claude.com/docs/en/about-claude/pricing
    static func table(in page: Data) -> [ModelPrice] {
        String(decoding: page, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { line in
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count >= 6, let name = cells[0].wholeMatch(of: /(Claude [A-Z][a-z]+ [\d.]+)(?: \((.*)\))?/)
            else {
                return nil
            }
            let prices = cells[1...4].map { $0.prefixMatch(of: /\$([\d.]+) \/ MTok/).flatMap { Double($0.1) } }
            guard let input = prices[0], let short = prices[1], let long = prices[2], let read = prices[3] else {
                return nil
            }
            let above = name.2.flatMap { $0.firstMatch(of: /over ([\d,]+) tokens/) }
                .flatMap { Int($0.1.replacing(",", with: "")) }
            return ModelPrice(
                model: name.1.lowercased().replacing(" ", with: "-").replacing(".", with: "-"), above: above ?? 0,
                input: input, shortWrite: short, longWrite: long, read: read)
        }
    }

    /// The one that counts for a prompt with so many tokens. An ID can have more around the name, such as a date or the
    /// name of a cloud; but what goes on with a number is another model.
    static func find(_ id: String, tokens: Int, in table: [ModelPrice]) -> ModelPrice? {
        let fitting = table.filter { price in
            guard price.above <= tokens, let found = id.range(of: price.model) else { return false }
            return id[found.upperBound...].prefixMatch(of: /\d|-\d{1,3}(?!\d)/) == nil
        }
        return fitting.max { ($0.model.count, $0.above) < ($1.model.count, $1.above) }
    }
}
