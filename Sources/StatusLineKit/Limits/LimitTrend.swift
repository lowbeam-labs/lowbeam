/// How the use of one limit has grown in its window. The limit belongs to the account, so all sessions add to one
/// record: each of them only hears of it with its own answers, and /usage is one more that does.
struct LimitTrend: Codable, Equatable {
    private struct Step: Codable, Equatable {
        var time: Double
        var percentage: Double
    }

    /// The use of the last while, an hour at most.
    struct Growth: Equatable {
        /// In points per second.
        var rate: Double
        /// In seconds.
        var span: Double
    }

    private static let hour = 3600.0
    /// Less growth could be the rounding of the percentage, and less time a single request.
    private static let leastGrowth = 2.0
    private static let leastTime = 600.0
    /// An account that has less than this when it is seen for the first time was hardly used before.
    private static let hardlyUsed = 5.0

    let resetsAt: Double
    /// The highest use that any session has heard of.
    private(set) var percentage: Double
    /// Each time it had grown by another point.
    private var steps: [Step] = []
    /// When the use was last set back, or the limit raised. What a session has heard before that no longer counts.
    private(set) var setBackAt: Double?
    /// When a session last had an answer that told of it.
    var confirmedAt: Double?

    /// `heardAt` is nil when nobody knows how old the number is.
    init(resetsAt: Double, percentage: Double, heardAt: Double?) {
        self.resetsAt = resetsAt
        self.percentage = percentage
        steps = heardAt.map { [Step(time: $0, percentage: percentage)] } ?? []
    }

    /// Takes a number that a session has heard. One of unknown age says how much is used, but not since when.
    mutating func record(_ percentage: Double, heardAt: Double?) {
        guard percentage > self.percentage else { return }
        self.percentage = percentage
        guard let heardAt, percentage - (steps.last?.percentage ?? -1) >= 1 else { return }
        steps.append(Step(time: max(heardAt, steps.last?.time ?? heardAt), percentage: percentage))
    }

    /// The numbers begin anew, with a lower one.
    mutating func setBack(to percentage: Double, now: Double) {
        self = LimitTrend(resetsAt: resetsAt, percentage: percentage, heardAt: now)
        setBackAt = now
    }

    /// The growth of the last hour, or nil when that is too little to go by.
    func lately(now: Double) -> Growth? {
        let start = now - Self.hour
        guard var first = steps.first(where: { $0.time >= start }) else { return nil }
        // Between two looks that are not far apart, the use has grown evenly, as far as anybody can know.
        if let before = steps.last(where: { $0.time < start }), first.time - before.time <= Self.hour {
            let share = (start - before.time) / (first.time - before.time)
            first = Step(time: start, percentage: before.percentage + (first.percentage - before.percentage) * share)
        }
        let growth = Growth(rate: (percentage - first.percentage) / (now - first.time), span: now - first.time)
        return growth.span >= Self.leastTime && percentage - first.percentage >= Self.leastGrowth ? growth : nil
    }

    /// What an average counts from: the first use of this window, and how much was used by then. Nil when that was
    /// before the first look. A window can be old by then: somebody has changed to another account, for example.
    var firstUse: (time: Double, percentage: Double)? {
        guard let first = steps.first, first.percentage < Self.hardlyUsed,
            let use = steps.first(where: { $0.percentage >= 1 })
        else { return nil }
        return (use.time, use.percentage)
    }
}
