import Foundation

/// What the numbers cover that Claude Code counts of a session: its cost, its time and its lines.
enum CountPeriod: Codable, Equatable {
    /// All of it.
    case session
    /// What came after this moment, in seconds since 1970. Then they have begun with nothing.
    case since(Double)
    /// All but a part that nobody has noted.
    case incomplete

    var start: Double? { if case .since(let time) = self { time } else { nil } }
}

/// Every process of Claude Code counts for itself. One that takes a session up again goes on from what was noted when
/// it was left. With /login they begin anew with nothing. After the program was cut off they go on from an older note,
/// or begin anew when there is none.
struct CountBook {
    /// One count, through all the processes that have gone on with it.
    private struct Count: Codable, Equatable {
        /// When it would have begun without a break, in seconds since 1970. This tells the counts of two windows apart.
        var start: Double
        /// How long the session went on by it, in seconds.
        var duration: Double
        var period: CountPeriod
    }

    /// So far apart can two readings of the same start be, in seconds. A count that is no older has only begun, and one
    /// was seen so shortly before its window was closed.
    private static let tolerance = 60.0
    /// So many seconds can lie between the start of a process and what its hook tells of that.
    private static let delay = 5.0
    /// How much longer a count has to be before that is noted, in seconds, so that not every look writes a file.
    private static let step = 30.0
    /// Two windows can have the same session open, but not many.
    private static let limit = 10

    /// Has to last for as long as a session can go on.
    var cache: Cache

    /// `duration` is how long the session went on, by the count of this process. `beginning` is when its conversation
    /// has begun, and nil before that. `resumedAt` is when this process has taken the session up again. `isNew` says
    /// that nobody has looked at the session before: then a hook can still be on its way.
    func period(
        of session: String, lasting duration: Double, begun beginning: Double?, resumedAt: Double?, isNew: Bool,
        now: Date
    ) -> CountPeriod {
        guard let beginning else { return .session }
        let key = "counts\n\(session)"
        let start = now.timeIntervalSince1970 - duration
        let isWhole = start <= beginning + Self.tolerance
        let known: [Count] = cache.value(for: key) ?? []
        if known.isEmpty, !isWhole, isNew, resumedAt == nil { return .session }

        var counts = known
        var count: Count
        if let index = counts.map(\.start).nearest(to: start, within: Self.tolerance)
            ?? (isWhole ? counts.firstIndex { $0.period == .session } : former(of: duration, in: counts))
        {
            count = counts.remove(at: index)
            if abs(count.start - start) >= Self.tolerance { count.start = start }
            if duration >= count.duration + Self.step { count.duration = duration }
        } else {
            count = Count(start: start, duration: duration, period: .since(start))
            // Whether the process has taken it over from an earlier one. Nil when no hook has told of that.
            let isCarriedOn = resumedAt.map { start < $0 - Self.delay }
            if isWhole || counts.isEmpty && isCarriedOn == true {
                count.period = .session
            } else if !counts.isEmpty, isCarriedOn ?? (duration >= Self.tolerance) {
                // It has gone back to something older than all that is known, maybe from before the last login.
                count.period = .incomplete
            }
        }
        // The one that was used last is the last one.
        counts = (counts + [count]).suffix(Self.limit)
        if counts != known { cache.store(counts, for: key) }
        return count.period
    }

    /// Which of them a longer one goes on with that has another start: the session was closed for a while.
    private func former(of duration: Double, in counts: [Count]) -> Int? {
        guard
            let closest = counts.indices.filter({ counts[$0].duration <= duration + 1 })
                .max(by: { counts[$0].duration < counts[$1].duration })
        else { return nil }
        // One that is longer than all the others has gone on where nobody could see it. Without the one that has begun
        // with the session, nobody can tell: it can be from before the others.
        let isLongest = counts.allSatisfy { $0.duration <= duration + 1 }
        let isFirstKnown = counts.contains { $0.period == .session }
        return isLongest && isFirstKnown || duration - counts[closest].duration < Self.tolerance ? closest : nil
    }
}
