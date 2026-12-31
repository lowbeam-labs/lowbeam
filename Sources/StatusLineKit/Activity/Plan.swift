/// How far the work at hand is, and how fast it goes. All times are in seconds since 1970.
struct Plan: Equatable {
    /// So much was done in so many seconds of work, since somebody counts.
    struct Pace: Equatable {
        var done: Int
        var seconds: Double
        /// How often it became more.
        var changes: Int
    }

    /// How much was done at which times, the oldest first. It begins where somebody began to count.
    typealias Course = [(time: Double, done: Int)]

    /// After so many times the usual pause, a step takes longer than others do, and after so many it may be that nobody
    /// works on it anymore.
    private static let patience = (usual: 1.5, greatest: 3.0)

    var done: Int
    var total: Int
    /// What is counted, such as "files".
    var unit: String
    var pace: Pace
    /// When it last became more.
    var lastDone: Double
    /// For how many seconds since then nobody could go on: a usage limit was reached, or the user had to answer first.
    var idle = 0.0
    /// When Claude has last said how much is done. Nil when that is known without its words.
    var lastSaid: Double?

    /// Nil as long as nothing was done since somebody counts. The one at hand is a part of the pace once it takes
    /// longer than the others, so that work that stands still does not end on time.
    func secondsPerStep(now: Double) -> Double? {
        guard pace.done > 0, pace.seconds > 0 else { return nil }
        return max(pace.seconds / Double(pace.done), (pace.seconds + elapsed(now)) / Double(pace.done + 1))
    }

    /// How much longer it takes, or nil when nobody can know or nothing is left.
    func secondsLeft(now: Double) -> Double? {
        guard let each = secondsPerStep(now: now) else { return nil }
        let left = Double(total - done) * each - min(max(0, elapsed(now)), each)
        return left > 0 ? left : nil
    }

    /// Whether a request that has begun at this time is about it: something was done for it since then, or lately.
    func isAtHand(since request: Double?, now: Double) -> Bool {
        lastDone >= request ?? .infinity || elapsed(now) <= Self.patience.greatest * pause
    }

    /// Whether a request is over that this was for, but not with all of it. What Claude has said on the way can be out
    /// of date by the end, but not its last words. And a list on which nothing was ever done is one that it does not
    /// keep.
    func isLeft(by request: Request, asked: Double) -> Bool {
        done > 0 && done < total && lastDone >= asked && lastSaid.map { $0 == request.ended } ?? true
    }

    /// Whether the next step takes longer than those before it.
    func level(now: Double) -> Level {
        switch elapsed(now) {
        case ...(Self.patience.usual * pause): .good
        case ...(Self.patience.greatest * pause): .warning
        default: .critical
        }
    }

    /// The usual time from one change to the next.
    private var pause: Double { pace.seconds / Double(max(1, pace.changes)) }

    /// For how long somebody has been at the next step.
    private func elapsed(_ now: Double) -> Double { now - lastDone - idle }
}

extension Plan {
    /// `request` is when the one at hand was asked for. What was a break since then has kept everybody from the next
    /// step.
    init(
        _ course: Course, of total: Int, unit: String, without breaks: [Break], since request: Double?,
        lastSaid: Double? = nil
    ) {
        let (first, last) = (course.first ?? (0, 0), course.last ?? (0, 0))
        // How long each step took at least and at most: something can have gone on with it during a break. Whoever has
        // done a step in a break was at work until then.
        let steps = zip(course, course.dropFirst()).map { former, next in
            let over = breaks.filter { $0.ended <= next.time }
            let all = over.seconds(from: former.time, to: next.time)
            let idle = over.filter(\.isIdle).seconds(from: former.time, to: next.time)
            let seconds = next.time - former.time
            return (done: next.done - former.done, least: seconds - all, most: seconds - idle)
        }
        let known = steps.filter { $0.least == $0.most }
        let done = known.reduce(0) { $0 + $1.done }
        let usual = done > 0 ? known.reduce(0) { $0 + $1.most } / Double(done) : nil
        // The others say how much of a break most likely was work. Where there are none, all of it can have been.
        let seconds = steps.reduce(0) { sum, step in
            sum + min(max(usual.map { $0 * Double(step.done) } ?? step.most, step.least), step.most)
        }
        self.init(
            done: last.done, total: total, unit: unit,
            pace: Pace(done: last.done - first.done, seconds: seconds, changes: steps.count), lastDone: last.time,
            idle: request.map { breaks.seconds(from: max($0, last.time), to: .infinity) } ?? 0, lastSaid: lastSaid)
    }

    /// From what Claude has said in a conversation, the newest last.
    init?(of goal: Goal, _ counts: [Count], without breaks: [Break], since request: Double?) {
        var series: [Count] = []
        var lower: Count?
        for count in counts where goal.fits(count) {
            if count.done >= series.last?.done ?? 0 {
                series.append(count)
                lower = nil
            } else if let first = lower, count.done >= first.done, count.time > first.time {
                // Whoever goes on from less than before has begun anew.
                (series, lower) = ([first, count], nil)
            } else {
                // Said only once, it can be a look back at a part.
                lower = count
            }
        }
        guard let last = series.last else { return nil }
        let course = series.reduce(into: Course()) { course, count in
            if count.done > course.last?.done ?? -1 { course.append((count.time, count.done)) }
        }
        self.init(course, of: goal.total, unit: goal.unit, without: breaks, since: request, lastSaid: last.time)
    }
}
