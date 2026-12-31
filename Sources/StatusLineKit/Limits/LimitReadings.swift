/// What a session knows of the limits of its account.
struct LimitReadings: Equatable {
    enum Reading: Equatable {
        case open(StatusInput.Limit, LimitTrend?)
        /// Its window has ended, and no answer has come since to tell of the next one.
        case reset
    }

    /// Without those that do not apply.
    var known: [LimitKind: Reading] = [:]
    /// When a session last had an answer that told of any of them, in seconds since 1970.
    var updatedAt: Double? {
        known.values.compactMap { if case .open(_, let trend) = $0 { trend?.confirmedAt } else { nil } }.max()
    }
    /// Whether the next answer can tell of limits that this session has not heard of yet.
    var areAwaited = false
    /// Whether the session goes by the plan of somebody. Nil before its first answer.
    var isOnPlan: Bool?
}
