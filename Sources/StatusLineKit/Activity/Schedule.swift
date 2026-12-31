import Foundation

/// When Claude goes on by itself, as with /loop.
struct Schedule: Codable, Equatable {
    struct Round: Equatable {
        /// Seconds since 1970.
        var time: Double
        /// How many seconds later it can begin.
        var delay = 0.0
    }

    /// What is known of the rounds so far, in seconds since 1970.
    struct Past {
        /// When the first one was going to begin, if Claude Code has said so.
        var first: Double?
        /// When it was time for the last one.
        var last: Double?
        /// When the session was taken up again in a new process.
        var resumed: Double?
    }

    /// No round begins later than this many seconds, or than half of the time to the next one:
    /// https://code.claude.com/docs/en/scheduled-tasks#how-late-a-recurring-task-runs
    private static let greatestDelay = 1800.0
    /// The one that is never late. It goes by the round before it or by the start of the program, and is shorter than
    /// its name, in seconds.
    private static let everyFiveMinutes = (expression: "*/5 * * * *", pause: 285.0)

    /// The one that everything else calls it by.
    var id: String?
    var expression: String
    var isRecurring: Bool

    /// The next round after that, or after this moment when nothing is known of any. Nil when there is none, or when
    /// nobody can read the expression.
    func next(after past: Past, or start: Double, calendar: Calendar) -> Round? {
        // It was time for the only one.
        if !isRecurring, let last = past.last { return Round(time: last) }
        guard let times = CronTimes(expression, calendar: calendar) else { return nil }
        if isRecurring, expression == Self.everyFiveMinutes.expression {
            let pause = Self.everyFiveMinutes.pause
            return Round(time: max(past.last ?? past.first.map { $0 - pause } ?? start, past.resumed ?? 0) + pause)
        }
        let next =
            if past.last == nil, let first = past.first { Round(time: first) } else {
                round(after: past.last ?? start, first: past.first, times)
            }
        // What was missed while the program was closed does not come anymore. What is only late does.
        guard let next, let resumed = past.resumed, next.time + next.delay <= resumed else { return next }
        return round(after: resumed, first: past.first, times)
    }

    private func round(after start: Double, first: Double?, _ times: CronTimes) -> Round? {
        guard let next = times.next(after: start) else { return nil }
        guard isRecurring else { return Round(time: next) }
        // With equal gaps, each round is as late as all the others.
        if let first, times.areEvenlySpaced, let delay = delay(of: first, times) { return Round(time: next + delay) }
        let gap = times.next(after: next).map { $0 - next } ?? .infinity
        return Round(time: next, delay: min(gap / 2, Self.greatestDelay))
    }

    /// How many seconds after one of these times it is. Nil when it is too far away from all of them.
    private func delay(of round: Double, _ times: CronTimes) -> Double? {
        var last: Double?
        var time = round - Self.greatestDelay - 1
        while let next = times.next(after: time), next <= round { (last, time) = (next, next) }
        return last.map { round - $0 }
    }
}
