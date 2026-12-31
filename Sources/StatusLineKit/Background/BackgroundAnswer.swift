import Foundation

/// What such a run prints: one JSON object with its answer and what it has cost.
struct BackgroundAnswer {
    /// Nil when it came to none, for example because it was not signed in or its budget was used up.
    var texts: JSONObject?
    /// In US dollars, also for a run without an answer.
    var cost: Double?

    init?(json: Data) {
        guard let root = JSONObject(parsing: json) else { return nil }
        texts = root.object("structured_output")
        cost = root.number("total_cost_usd")
    }
}

extension String {
    /// Whether somebody could open or run something that is in it. An answer comes from somebody who has read files and
    /// pages of others, and the user is going to trust it.
    var hasMoreThanWords: Bool {
        ["://", "www.", "$(", "|", "&&"].contains(where: contains)
            // An address, but not Next.js/React.
            || contains(/[a-z0-9-]\.(?!js\/|net\/)[a-z]{2,}\//.ignoresCase())
    }
}
