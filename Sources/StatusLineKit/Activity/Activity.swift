/// What is going on in a session, and in all of them together.
struct Activity: Equatable {
    var agentsRunning = 0
    /// For how long the first of them has been at work, in seconds.
    var longestAgent: Double?
    var agentsDone = 0
    /// Those that have failed or were stopped.
    var agentsFailed = 0

    /// Whether Claude Code keeps a file of the conversation, from which all of the following comes.
    var isSaved = true
    /// When the conversation has begun, in seconds since 1970.
    var began: Double?
    /// What the cost, the time and the lines cover that Claude Code tells of.
    var counted = CountPeriod.session
    /// Since when it counts the use of the cache, in seconds since 1970. Nil when that is since the session has begun.
    var cacheCountedSince: Double?
    /// Everything that went through the models in the last minutes, for the conversation and for its agents, as an
    /// average for one minute.
    var tokensPerMinute: Int?
    /// What this session costs in an hour, by its last minutes, in US dollars.
    var dollarsPerHour: Double?
    /// How long an answer takes on average, in seconds.
    var latency: Double?
    /// By how many tokens the context grows in a second.
    var contextGrowth: Double?

    /// Everything that can be counted in the conversation. Nil as long as nobody has counted.
    var totals: ConversationTotals?
    var work: CurrentWork?
    var arrival: Arrival?
    /// When there was an answer last, in seconds since 1970.
    var lastAnswer: Double?
    /// The error that the last turn has ended with, unless there was an answer since.
    var trouble: Trouble?
    var everywhere = PulseBoard.Total()
}

/// A turn that has ended with an error.
struct Trouble: Codable, Equatable {
    /// Such as rate_limit, see https://code.claude.com/docs/en/hooks#stopfailure-input
    var error: String
    /// Seconds since 1970.
    var time: Double
}
