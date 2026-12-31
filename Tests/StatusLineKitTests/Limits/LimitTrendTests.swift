import Testing

@testable import StatusLineKit

struct LimitTrendTests {
    /// A trend that began at 0 with the first percentage and then heard of the others, each at its minute.
    private func trend(_ first: Double, then later: [(minute: Double, percentage: Double)]) -> LimitTrend {
        var trend = LimitTrend(resetsAt: 1_000_000, percentage: first, heardAt: 0)
        for (minute, percentage) in later { trend.record(percentage, heardAt: minute * 60) }
        return trend
    }

    /// The growth of the last hour in points, and the minutes it is known for.
    private func lately(_ trend: LimitTrend, minute: Double) -> [Double]? {
        trend.lately(now: minute * 60).map { [($0.rate * $0.span * 100).rounded() / 100, $0.span / 60] }
    }

    @Test("The growth is that of the last hour, up to now, also when nobody looked exactly an hour ago")
    func growth() {
        let trend = trend(70, then: [(10, 71), (30, 73), (50, 75), (70, 77)])
        #expect(lately(self.trend(70, then: [(10, 71), (30, 73)]), minute: 40) == [3, 40])
        #expect(lately(trend, minute: 70) == [6, 60])
        #expect(lately(trend, minute: 80) == [5, 60])
    }

    @Test("A number of unknown age does not say when the use has begun")
    func firstUseOfUnknownAge() {
        var trend = LimitTrend(resetsAt: 1_000_000, percentage: 0, heardAt: 0)
        trend.record(3, heardAt: nil)
        #expect(trend.percentage == 3)
        trend.record(5, heardAt: 6000)
        #expect(trend.firstUse?.time == 6000)
    }

    @Test("A number that comes late does not turn the time back")
    func lateNumber() {
        let trend = trend(60, then: [(5, 62), (4, 64)])
        #expect(lately(trend, minute: 64.5) == [2.2, 60])
    }

    @Test("Fast use counts all the more, however many points come at once")
    func fastUse() {
        let fast = trend(11, then: (1...16).map { (180 + Double($0) * 6, 11 + Double($0) * 5) })
        #expect(lately(fast, minute: 276) == [50, 60])
        #expect(lately(trend(62, then: [(25, 66), (50, 70)]), minute: 50) == [8, 50])
    }

    @Test("What was used while nobody looked for more than an hour is not taken for the last one")
    func gaps() {
        let trend = trend(20, then: [(480, 50), (500, 52)])
        #expect(lately(trend, minute: 500) == [2, 20])
        #expect(lately(self.trend(50, then: [(55, 60)]), minute: 65) == [9.09, 60])
        #expect(lately(self.trend(50, then: [(66, 60)]), minute: 80) == nil)
    }

    @Test("A percentage that grows in small parts is counted in full")
    func smallParts() {
        let trend = trend(70, then: (1...50).map { (Double($0), 70 + Double($0) / 10) })
        #expect(trend.percentage == 75)
        #expect(lately(trend, minute: 50) == [5, 50])
    }

    @Test("Too little time, too little growth, or an hour without any says nothing")
    func tooLittle() {
        #expect(lately(trend(70, then: [(9, 72)]), minute: 9) == nil)
        #expect(lately(trend(70, then: [(30, 71)]), minute: 59) == nil)
        #expect(lately(trend(70, then: [(10, 72), (20, 74)]), minute: 90) == nil)
    }

    @Test("The highest number that anybody has heard of counts: a session that is idle still has an old one")
    func oldNumbers() {
        let trend = trend(80, then: [(5, 81), (6, 76), (7, 80), (8, 81.5)])
        #expect(trend.percentage == 81.5)
        #expect(trend == self.trend(80, then: [(5, 81), (8, 81.5)]))
    }

    @Test("A number of unknown age says how much is used, but gives no pace")
    func unknownAge() {
        var trend = LimitTrend(resetsAt: 1_000_000, percentage: 55, heardAt: nil)
        trend.record(70, heardAt: 60)
        #expect(trend.percentage == 70 && trend.firstUse == nil)
        #expect(lately(trend, minute: 20) == nil)
        trend.record(80, heardAt: nil)
        trend.record(82, heardAt: 1200)
        #expect(trend.percentage == 82)
        #expect(lately(trend, minute: 20) == [12, 19])
    }

    @Test("Two looks that arrive in the wrong order do not turn the time around")
    func order() {
        var trend = trend(70, then: [(20, 72)])
        trend.record(74, heardAt: 600)
        #expect(lately(trend, minute: 30) == [4, 30])
        #expect(lately(trend, minute: 85) == nil)
    }

    @Test("Set back, it begins anew and knows since when")
    func setBack() {
        var trend = trend(0, then: [(5, 1), (9, 2)])
        trend.setBack(to: 0, now: 600)
        #expect(trend.percentage == 0 && trend.setBackAt == 600 && trend.firstUse == nil)
        trend.record(1, heardAt: 900)
        #expect(trend.firstUse?.time == 900 && trend.setBackAt == 600)
    }

    @Test("The first use is the first one that was seen, unless much was used before, and nothing makes it forget")
    func firstUse() {
        #expect(trend(0, then: []).firstUse == nil)
        #expect(trend(5, then: [(5, 6)]).firstUse == nil)
        let first = trend(0, then: [(5, 1), (9, 2), (3000, 52), (3010, 56)]).firstUse
        #expect(first?.time == 300 && first?.percentage == 1)
        let small = trend(4, then: [(5, 6)]).firstUse
        #expect(small?.time == 0 && small?.percentage == 4)
    }
}
