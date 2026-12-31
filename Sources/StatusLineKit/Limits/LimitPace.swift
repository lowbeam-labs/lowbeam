/// Where a limit is heading.
enum LimitPace: Equatable {
    /// It does not say when it resets, or how long it is.
    case unknown
    /// Nothing is used yet.
    case unused
    /// It has not been in use for long enough to tell.
    case tooEarly
    /// It resets first, and this much of it is used by then.
    case lasts(percentage: Double, Basis)
    case runsOut(seconds: Double, Basis)
    case reached

    /// What an estimate goes by.
    enum Basis: Equatable {
        /// The use since then, with its nights and breaks.
        case average(since: Double)
        /// The use of the last so many seconds, an hour at most.
        case lately(seconds: Double)
    }

    /// An average counts once a limit has been in use for a tenth of its window, or for half a day: before that, a few
    /// requests would decide it.
    private static let leastShare = 0.1
    private static let leastTime = 12 * 3600.0

    /// How long people work in a row.
    private static let stretch = 5 * 3600.0
    /// The part of the days to come in which they work as they did in the last hour: six hours of each. Of all the
    /// parts that were tried on simulated weeks, of office workers as well as of agents that never stop, it was right
    /// most often.
    private static let workingShare = 0.25
    /// Less than this says nothing about days.
    private static let leastSpan = 1800.0

    /// `start` is when the window has begun. All times are in seconds since 1970.
    init(percentage: Double, start: Double?, resetsAt: Double?, trend: LimitTrend? = nil, now: Double) {
        guard percentage < 100 else {
            self = .reached
            return
        }
        guard percentage > 0 else {
            self = .unused
            return
        }
        guard let start, let resetsAt else {
            self = .unknown
            return
        }
        let left = resetsAt - now
        let rest = 100 - percentage

        // The time before the first use says nothing, however old the window was by then.
        let first = trend?.firstUse
        let began = first?.time ?? start
        let elapsed = now - began
        let isLongEnough = elapsed >= min((resetsAt - start) * Self.leastShare, Self.leastTime)
        let average = isLongEnough ? (percentage - (first?.percentage ?? 0)) / elapsed : nil
        let averageEnd = average.map { rest / $0 } ?? .infinity

        if let lately = trend?.lately(now: now),
            rest / lately.rate < min(averageEnd, left, Self.reach(of: lately, left: left))
        {
            self = .runsOut(seconds: rest / lately.rate, .lately(seconds: lately.span))
        } else if averageEnd < left {
            self = .runsOut(seconds: averageEnd, .average(since: began))
        } else if let average {
            self = .lasts(percentage: percentage + average * left, .average(since: began))
        } else {
            self = .tooEarly
        }
    }

    /// How far ahead the last hour says something.
    private static func reach(of lately: LimitTrend.Growth, left: Double) -> Double {
        lately.span < leastSpan ? stretch : max(stretch, left * workingShare)
    }
}
