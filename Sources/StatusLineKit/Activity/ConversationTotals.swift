/// What can be counted in a conversation. Two parts of it add up to the whole.
struct ConversationTotals: Codable, Equatable {
    /// How often the context was compacted.
    var compactions = 0
    /// How often each skill was used, by its name.
    var skills: [String: Int] = [:]
    /// How often each tool was used, by its name.
    var tools: [String: Int] = [:]
    /// Whether what has ended in the background has failed, by its ID. What was started again can end twice, and then
    /// the last word counts.
    var hasFailed: [String: Bool] = [:]

    mutating func add(_ later: ConversationTotals) {
        compactions += later.compactions
        skills.merge(later.skills, uniquingKeysWith: +)
        tools.merge(later.tools, uniquingKeysWith: +)
        hasFailed.merge(later.hasFailed) { $1 }
    }

    /// The IDs of what has failed.
    var failures: Set<String> { Set(hasFailed.filter { $0.value }.keys) }

    /// The same for whoever adds a later part to it. What has succeeded only matters for an earlier one.
    var beginning: ConversationTotals {
        var totals = self
        totals.hasFailed = hasFailed.filter { $0.value }
        return totals
    }
}
