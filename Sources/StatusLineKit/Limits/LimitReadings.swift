/// What a session knows of the limits of its account.
struct LimitReadings: Equatable {
    enum Reading: Equatable {
        case open(StatusInput.Limit, LimitTrend?)
        /// Its window has ended, and nobody has told of the next one since.
        case reset
    }

    /// What can tell of limits that nobody knows yet.
    enum Source {
        /// The next answer.
        case answer
        /// Claude Code itself, which is just being asked.
        case usage
    }

    /// Without those that do not apply.
    var known: [LimitKind: Reading] = [:]
    /// When /usage has told of them, in seconds since 1970. Nil for those that come with the answers.
    var lookedUpAt: Double?
    /// When anybody has last told of any of them: /usage, or an answer in one of the sessions.
    var updatedAt: Double? {
        lookedUpAt
            ?? known.values.compactMap { if case .open(_, let trend) = $0 { trend?.confirmedAt } else { nil } }.max()
    }
    /// From this age on, in seconds, it is worth a warning how old they are.
    var staleAfter = 1800.0
    /// What tells of them next. Nil when they are known, and when there are none that anybody tells of.
    var awaited: Source?
    /// Whether the session goes by the plan of somebody. Nil before its first answer.
    var isOnPlan: Bool?
}
