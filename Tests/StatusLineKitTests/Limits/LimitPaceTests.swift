import Testing

@testable import StatusLineKit

struct LimitPaceTests {
    private static let hour = 3600.0
    private static let day = 24 * hour
    private static let week = 7 * day

    /// The pace of a weekly limit that began at 0.
    private func weekly(_ percentage: Double, day: Double, trend: LimitTrend? = nil) -> LimitPace {
        LimitPace(percentage: percentage, start: 0, resetsAt: Self.week, trend: trend, now: day * Self.day)
    }

    /// The pace of a five-hour limit that began at 0.
    private func fiveHour(_ percentage: Double, hour: Double) -> LimitPace {
        LimitPace(percentage: percentage, start: 0, resetsAt: 5 * Self.hour, trend: nil, now: hour * Self.hour)
    }

    /// Steady use that would use up the rest in so many hours, going on for some minutes until a day of the week.
    private func use(to percentage: Double, endingIn hours: Double, for minutes: Int = 60, day: Double) -> LimitTrend {
        let now = day * Self.day
        let perMinute = (100 - percentage) / hours / 60
        var trend = LimitTrend(
            resetsAt: Self.week, percentage: percentage - perMinute * Double(minutes),
            heardAt: now - Double(minutes) * 60)
        for minute in 1...minutes {
            trend.record(
                percentage - perMinute * Double(minutes - minute), heardAt: now - Double(minutes - minute) * 60)
        }
        return trend
    }

    private func isLately(_ pace: LimitPace) -> Bool {
        if case .runsOut(_, .lately) = pace { true } else { false }
    }

    @Test(
        "Use no further along than the clock lasts until the reset, and says how far it gets",
        arguments: zip([1, 20, 50], [2, 40, 100]))
    func lasts(percentage: Double, atTheReset: Double) {
        #expect(weekly(percentage, day: 3.5) == .lasts(percentage: atTheReset, .average(since: 0)))
    }

    @Test("Use ahead of the clock runs out: 80 % in two and a half hours leaves a quarter of that")
    func runsOut() {
        #expect(fiveHour(80, hour: 2.5) == .runsOut(seconds: 2250, .average(since: 0)))
    }

    @Test("The last hour counts where it says sooner, even when the use so far is behind the clock")
    func lately() throws {
        // 84 hours before the reset, 14 % and as busy as an hour can be.
        guard
            case .runsOut(let seconds, .lately(let span)) = weekly(
                14, day: 3.5, trend: use(to: 14, endingIn: 7, day: 3.5))
        else {
            Issue.record("It does not go by the last hour")
            return
        }
        #expect(abs(seconds - 7 * Self.hour) < 60)
        #expect(span == Self.hour)
        // After half a day with 60 %, the average says 8 hours and the last hour 15.
        #expect(
            weekly(60, day: 0.5, trend: use(to: 60, endingIn: 15, day: 0.5))
                == .runsOut(seconds: 8 * Self.hour, .average(since: 0)))
    }

    @Test(
        "The last hour reaches five hours ahead, or a quarter of the time left, and never beyond the reset",
        arguments: [(day: 3.5, reach: 21.0), (day: 6.5, reach: 5), (day: 6.9, reach: 2.4)])
    func reach(day: Double, reach: Double) {
        #expect(isLately(weekly(40, day: day, trend: use(to: 40, endingIn: reach * 0.97, day: day))))
        #expect(!isLately(weekly(40, day: day, trend: use(to: 40, endingIn: reach * 1.03, day: day))))
    }

    @Test("Less than half an hour says something about the next five hours, and nothing about days")
    func shortUse() {
        #expect(!isLately(weekly(40, day: 3.5, trend: use(to: 40, endingIn: 8, for: 29, day: 3.5))))
        #expect(isLately(weekly(40, day: 3.5, trend: use(to: 40, endingIn: 8, for: 30, day: 3.5))))
        #expect(isLately(weekly(40, day: 3.5, trend: use(to: 40, endingIn: 4.8, for: 29, day: 3.5))))
    }

    @Test("An average needs a tenth of the window or half a day; the last hour counts from the start")
    func tooEarly() {
        #expect(fiveHour(95, hour: 0.49) == .tooEarly)
        #expect(fiveHour(5, hour: 0.5) == .lasts(percentage: 50, .average(since: 0)))
        #expect(weekly(40, day: 0.49) == .tooEarly)
        #expect(weekly(5, day: 0.5) == .lasts(percentage: 70, .average(since: 0)))
        #expect(isLately(weekly(14, day: 0.06, trend: use(to: 14, endingIn: 7, day: 0.06))))
        // A clock that was set back.
        #expect(weekly(40, day: -1) == .tooEarly)
    }

    /// An account that somebody has changed to in the middle of its week: it was still unused on day 2.
    private func changedAccount(_ percentage: Double, hoursOfUse: Int) -> LimitPace {
        let start = 2 * Self.day
        var trend = LimitTrend(resetsAt: Self.week, percentage: 0, heardAt: start - 60)
        for hour in 0...hoursOfUse {
            trend.record(
                1 + (percentage - 1) * Double(hour) / Double(hoursOfUse), heardAt: start + Double(hour) * Self.hour)
        }
        return LimitPace(
            percentage: percentage, start: 0, resetsAt: Self.week, trend: trend,
            now: start + Double(hoursOfUse) * Self.hour)
    }

    @Test("The average begins with the first use, because the time before that says nothing")
    func firstUse() {
        let start = 2 * Self.day
        #expect(changedAccount(7, hoursOfUse: 11) == .tooEarly)
        // 12 points in 12 hours: 87 more take 87 hours, and there are 108 left.
        #expect(changedAccount(13, hoursOfUse: 12) == .runsOut(seconds: 87 * Self.hour, .average(since: start)))
        #expect(changedAccount(7, hoursOfUse: 12) == .lasts(percentage: 61, .average(since: start)))
    }

    @Test("A limit that is used up is reached, however early that happens")
    func reached() {
        #expect(weekly(100, day: 0.01) == .reached)
        #expect(weekly(104, day: 0.01) == .reached)
    }

    @Test("Without any use there is nothing to estimate, and without a reset time no way to")
    func nothingToGoBy() {
        #expect(weekly(0, day: 0.01) == .unused)
        #expect(LimitPace(percentage: 80, start: nil, resetsAt: nil, now: 0) == .unknown)
        #expect(LimitPace(percentage: 80, start: nil, resetsAt: Self.week, now: 0) == .unknown)
        #expect(LimitPace(percentage: 100, start: nil, resetsAt: nil, now: 0) == .reached)
    }
}
