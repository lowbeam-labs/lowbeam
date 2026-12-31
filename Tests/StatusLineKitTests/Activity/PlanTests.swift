import Testing

@testable import StatusLineKit

struct PlanTests {
    private func counts(_ values: [(time: Double, done: Int)], total: Int = 12, noun: String = "") -> [Count] {
        values.map { Count(time: $0.time, done: $0.done, total: total, noun: noun) }
    }

    private func counted(_ counts: [Count]) -> Plan? {
        let goal = Goal(quote: "1 of 12 findings", unit: "findings", messages: ["1 of 12 findings"])
        return goal.flatMap { Plan(of: $0, counts, without: [], since: nil) }
    }

    @Test("What is left takes as long as what was done, and the step at hand has begun with the last one")
    func pace() {
        let plan = Plan(done: 7, total: 12, unit: "", began: 0, lastDone: 700, changes: 7)
        #expect(plan.secondsPerStep(now: 700) == 100)
        #expect(plan.secondsLeft(now: 700) == 500)
        #expect(plan.secondsLeft(now: 760) == 440)
        #expect(plan.secondsLeft(now: 800) == 400)
    }

    @Test("Work that stands still does not end on time")
    func standstill() {
        let plan = Plan(done: 7, total: 12, unit: "", began: 0, lastDone: 700, changes: 7)
        #expect(plan.secondsPerStep(now: 1600) == 200)
        #expect(plan.secondsLeft(now: 1600) == 800)
        #expect(plan.secondsLeft(now: 80_000) == 40_000)
    }

    @Test("Nobody knows a pace before something was done, and nothing is left of what is done")
    func unknown() {
        #expect(Plan(done: 0, total: 12, unit: "", began: 0, lastDone: 0, changes: 0).secondsLeft(now: 50) == nil)
        #expect(
            Plan(done: 7, total: 12, unit: "", began: 0, doneBefore: 7, lastDone: 0, changes: 0).secondsLeft(now: 50)
                == nil)
        #expect(Plan(done: 12, total: 12, unit: "", began: 0, lastDone: 60, changes: 12).secondsLeft(now: 70) == nil)
        // The last step takes longer than any before it: nobody can say how much longer.
        let last = Plan(done: 11, total: 12, unit: "", began: 0, lastDone: 1100, changes: 11)
        #expect(last.secondsLeft(now: 1150) == 50)
        #expect(last.secondsLeft(now: 1200) == nil)
        #expect(last.secondsLeft(now: 5000) == nil)
    }

    @Test("What was done before anybody counted says nothing about the pace")
    func doneBefore() {
        let plan = counted(counts([(100, 5), (200, 6), (400, 8), (450, 8)]))
        #expect(
            plan
                == Plan(
                    done: 8, total: 12, unit: "findings", began: 100, doneBefore: 5, lastDone: 400, changes: 2,
                    lastSaid: 450))
        #expect(plan?.secondsPerStep(now: 400) == 100)
    }

    @Test("Whoever counts less than before has begun anew")
    func anew() {
        let plan = counted(counts([(100, 5), (200, 11), (300, 2), (500, 4)]))
        #expect(
            plan
                == Plan(
                    done: 4, total: 12, unit: "findings", began: 300, doneBefore: 2, lastDone: 500, changes: 1,
                    lastSaid: 500))
    }

    @Test("A lower number that is said only once is a look back at a part")
    func lookBack() {
        let plan = Plan(
            done: 9, total: 12, unit: "findings", began: 100, doneBefore: 7, lastDone: 400, changes: 2, lastSaid: 400)
        #expect(counted(counts([(100, 7), (200, 8), (300, 4), (400, 9)])) == plan)
        #expect(counted(counts([(100, 7), (200, 8), (300, 4)]))?.done == 8)
        // Two parts in one message.
        #expect(counted(counts([(100, 7), (200, 8), (300, 3), (300, 5)]))?.done == 8)
        #expect(counted(counts([(100, 7), (200, 8), (300, 4), (350, 3)]))?.done == 8)
    }

    @Test("A plan is at hand when something was done for it in this request, or lately")
    func isAtHand() {
        let plan = Plan(done: 5, total: 8, unit: "", began: 0, lastDone: 500, changes: 5)
        #expect(plan.isAtHand(since: 400, now: 90_000))
        #expect(plan.isAtHand(since: 600, now: 800))
        #expect(!plan.isAtHand(since: 600, now: 801))
        #expect(!plan.isAtHand(since: nil, now: 90_000))
        #expect(!Plan(done: 0, total: 8, unit: "", began: 0, lastDone: 0, changes: 0).isAtHand(since: 5, now: 6))
    }

    @Test("A request leaves a plan when something was done for it, but not all, and when its last words say so")
    func isLeft() {
        var request = Request()
        for moment in [.prompt(time: 100), .end(.completed, time: 600, agents: 0)] as [ConversationLines.Moment] {
            request.follow(moment)
        }
        let isLeft = { (done: Int, lastDone: Double, lastSaid: Double?) in
            Plan(
                done: done, total: 8, unit: "", began: 0, lastDone: lastDone, changes: done, lastSaid: lastSaid
            ).isLeft(by: request, asked: 100)
        }
        #expect(isLeft(5, 500, nil) && isLeft(5, 500, 600) && isLeft(1, 100, nil))
        #expect(!isLeft(8, 500, nil) && !isLeft(5, 99, nil) && !isLeft(5, 500, 599))
        // Claude often makes a list and does not keep it.
        #expect(!isLeft(0, 500, nil))
    }

    @Test("A step takes longer than usual after one and a half times the usual pause, and far too long after three")
    func levels() {
        let plan = Plan(done: 5, total: 8, unit: "", began: 0, lastDone: 500, changes: 5)
        #expect([500, 650, 651, 800, 801].map(plan.level) == [.good, .good, .warning, .warning, .critical])
    }

    /// How far something is with these breaks, in which something else was at work or not.
    private func plan(
        _ course: Plan.Course, _ breaks: [(Double, Double)], isIdle: Bool = true, since request: Double? = 0
    ) -> Plan {
        let breaks = breaks.map { Break(began: $0.0, ended: $0.1, isIdle: isIdle) }
        return Plan(course, of: 12, unit: "", without: breaks, since: request)
    }

    @Test("A break in which nothing was at work does not count for the pace")
    func breaks() {
        let course = [(0, 0), (100, 1), (200, 2), (5000, 4), (5100, 5)] as Plan.Course
        let rested = plan(course, [(250, 4950)])
        #expect(rested.pace == .init(done: 5, seconds: 400, changes: 4))
        #expect((rested.done, rested.lastDone) == (5, 5100))
        #expect(rested.secondsLeft(now: 5100) == 560)
        #expect(plan(course, []).secondsPerStep(now: 5100) == 1020)
        #expect(plan([(0, 0), (5000, 1)], [(50, 4950)]).secondsPerStep(now: 5000) == 100)
        // Only the part of it that lies in between counts, and several add up.
        #expect(plan([(0, 0), (100, 1)], [(-500, 25), (50, 60)]).pace.seconds == 65)
        #expect(plan([(20, 0), (100, 1), (100, 2)], [(-500, 30)]).pace == .init(done: 2, seconds: 70, changes: 2))
    }

    @Test("What is ticked off together after a break took as long as the work before it")
    func burst() {
        let course = [(0, 0), (9000, 1), (9000.2, 2), (9000.4, 3)] as Plan.Course
        for isIdle in [true, false] {
            let plan = plan(course, [(1800, 8900)], isIdle: isIdle)
            #expect(abs(plan.pace.seconds - 1900.4) < 0.001)
            #expect(plan.level(now: 9010) == .good)
        }
    }

    @Test("When something was at work during a break, the other steps say how much of it was work, or else all of it")
    func sharedBreaks() {
        let course = [(0, 0), (100, 1), (200, 2), (5000, 4), (5100, 5)] as Plan.Course
        // Two steps of 100 seconds each.
        #expect(plan(course, [(250, 4950)], isIdle: false).pace.seconds == 500)
        // Something has gone on with it all the time, at the same pace.
        let download = [(0, 0), (100, 1), (200, 2), (1200, 11), (1300, 12)] as Plan.Course
        #expect(plan(download, [(210, 1190)], isIdle: false).pace.seconds == 1200)
        #expect(plan(download, [(210, 1190)]).pace.seconds == 320)
        #expect(plan([(0, 0), (5000, 1)], [(50, 4950)], isIdle: false).secondsPerStep(now: 5000) == 5000)
        // Whoever does something in a break was at work until then.
        let team = [(0, 0), (600, 1), (1200, 2), (1800, 3)] as Plan.Course
        #expect(plan(team, [(60, 1300)]).pace.seconds == 1700)
        #expect(plan(team, [(60, 1300)], isIdle: false).pace.seconds == 1800)
    }

    @Test("While a limit keeps everybody from the step at hand, it does not get late")
    func idle() {
        let course = [(0, 0), (100, 1), (200, 2)] as Plan.Course
        let limited = plan(course, [(250, 4950)])
        #expect(limited.idle == 4700)
        #expect(limited.secondsLeft(now: 4960) == 940)
        #expect(limited.secondsPerStep(now: 5100) == 400.0 / 3)
        #expect([4960, 5050, 5051, 5200, 5201].map(limited.level) == [.good, .good, .warning, .warning, .critical])
        #expect(limited.isAtHand(since: 300, now: 5200) && !limited.isAtHand(since: 300, now: 5201))
        // With another request, or when nobody knows when it was asked for, it is a break like any other.
        for request in [4950, nil] as [Double?] {
            let other = plan(course, [(250, 4950)], since: request)
            #expect(other.idle == 0)
            #expect(!other.isAtHand(since: request, now: 4960))
        }
    }

    @Test("What Claude has counted before and after a break is measured in the same way")
    func countsAroundABreak() {
        let goal = Goal(quote: "1 of 12 findings", unit: "findings", messages: ["1 of 12 findings"])
        let said = counts([(0, 1), (100, 2), (200, 3), (250, 3), (9000, 7), (9100, 8)])
        for (isIdle, seconds) in [(true, 410.0), (false, 700)] {
            let breaks = [Break(began: 260, ended: 8950, isIdle: isIdle)]
            let plan = goal.flatMap { Plan(of: $0, said, without: breaks, since: 0) }
            #expect(plan?.pace == .init(done: 7, seconds: seconds, changes: 4))
            #expect((plan?.lastDone, plan?.lastSaid) == (9100, 9100))
        }
    }

    @Test("Other counts are left out, and without any there is no plan")
    func others() {
        let mixed =
            counts([(100, 5)]) + counts([(110, 1)], total: 30) + counts([(120, 11)], noun: "tests") + counts([(200, 6)])
        #expect(counted(mixed)?.done == 6)
        #expect(counted(mixed)?.pace.seconds == 100)
        #expect(counted(counts([(110, 1)], total: 30)) == nil)
        #expect(counted([]) == nil)
    }
}
