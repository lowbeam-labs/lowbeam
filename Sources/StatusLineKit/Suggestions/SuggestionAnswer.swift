import Foundation

/// What such a run prints: one JSON object with the suggestion and what it cost.
struct SuggestionAnswer {
    /// Nil when the run came to no suggestion, for example because it was not signed in or its budget was used up, and
    /// when what it says is none.
    var suggestion: String?
    /// In US dollars, also for a run without a suggestion.
    var cost: Double?
    /// Whether the run said that there is too little in the codebase to go by.
    var isDeclined: Bool
    /// Whether it said something else than a sentence that can be shown.
    var isRefused: Bool

    init?(json: Data) {
        guard let answer = BackgroundAnswer(json: json) else { return nil }
        let text = answer.texts?.string("suggestion")
        let sentence = text.flatMap(Self.sentence)
        // Whoever plans it gets all of it, so there must not be more than the user has seen.
        suggestion = sentence.flatMap {
            $0.count > SuggestionRequest.length * 3 / 2 || $0.hasMoreThanWords ? nil : $0
        }
        isDeclined = text != nil && sentence == nil
        isRefused = sentence != nil && suggestion == nil
        cost = answer.cost
    }

    /// One line, without the label that some models repeat although they are told not to, also in bold, and without the
    /// backslashes that they put in front of quotes.
    private static func sentence(_ text: String) -> String? {
        let line = text.replacing(#"\""#, with: #"""#).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(line.trimmingPrefix(/\**build next:\**\s*/.ignoresCase())).displayable
    }
}
