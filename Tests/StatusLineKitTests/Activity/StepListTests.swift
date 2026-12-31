import Testing

@testable import StatusLineKit

struct StepListTests {
    /// A list on which these steps were added and done at these times. One without an end is still to be done.
    private func list(_ steps: [(id: String, opened: Double, closed: Double?)]) -> StepList {
        var list = StepList()
        for step in steps { list.open(step.id, at: step.opened) }
        for step in steps { step.closed.map { list.close(step.id, at: $0) } }
        return list
    }

    private func plan(
        _ done: Int, of total: Int, began: Double, lastDone: Double, doneBefore: Int = 0
    ) -> Plan {
        Plan(
            done: done, total: total, unit: "steps", began: began, doneBefore: doneBefore, lastDone: lastDone,
            changes: done - doneBefore)
    }

    @Test("It says how much is done, until nothing is left")
    func progress() {
        var list = StepList()
        #expect(list.plan(since: 0, now: 5) == nil)
        for id in ["1", "2", "3"] { list.open(id, at: 10) }
        #expect(list.plan(since: 0, now: 11) == plan(0, of: 3, began: 10, lastDone: 10))
        list.close("2", at: 70)
        list.close("2", at: 80)
        #expect(list.plan(since: 0, now: 81) == plan(1, of: 3, began: 10, lastDone: 70))
        // Somebody finds more to do, also after everything was done.
        for id in ["1", "3"] { list.close(id, at: 90) }
        #expect(list.plan(since: 0, now: 95) == nil)
        for id in ["4", "5"] { list.open(id, at: 100) }
        #expect(list.plan(since: 0, now: 101) == plan(3, of: 5, began: 10, lastDone: 90))
    }

    @Test("A step that somebody takes up again is not done, until it is done once more")
    func reopened() {
        var list = list([("1", 10, 20), ("2", 10, 30), ("3", 10, nil)])
        let plan = { (opened: [String: Double]) in list.plan(since: 0, opened: opened, now: 100) }
        #expect(plan([:])?.done == 2)
        // Whoever begins with a step sets it to that, too, and that is before it is done.
        #expect(plan(["1": 12, "2": 29, "3": 40])?.done == 2)
        #expect(plan(["1": 40])?.done == 1)
        #expect(plan(["1": 40, "2": 41])?.done == 0)
        list.close("1", at: 60)
        #expect(plan(["1": 40])?.done == 2)
        #expect(plan(["1": 40])?.lastDone == 60)
        // Without that, the first time counts, and so does the last one when it was done again and again.
        #expect(plan([:])?.lastDone == 30)
        list.close("1", at: 80)
        #expect(plan(["1": 70])?.lastDone == 80)
        #expect(plan(["1": 90])?.done == 1)
        // One that was the last to be left.
        list.close("3", at: 85)
        #expect(plan([:]) == nil)
        #expect(plan(["2": 90])?.done == 2)
    }

    @Test("In whatever order somebody hears that a step was done, it was done at the same times")
    func orderOfEnds() {
        for times in [[20.0, 60, 80], [80, 20, 60], [60, 80, 20]] {
            var list = StepList()
            list.open("1", at: 10)
            list.open("2", at: 10)
            for time in times { list.close("1", at: time) }
            #expect(list.plan(since: 0, now: 100)?.lastDone == 20)
            #expect(list.plan(since: 0, opened: ["1": 70], now: 100)?.lastDone == 80)
        }
        // When its end is heard of first, that is still after its beginning, and what was before belongs to another
        // one.
        var list = StepList()
        for (id, time) in [("1", 5.0), ("1", 30), ("2", 30), ("2", 40)] { list.close(id, at: time) }
        for id in ["1", "2", "3"] { list.open(id, at: 10) }
        #expect(list.plan(since: 0, now: 100)?.done == 2)
        #expect(list.plan(since: 0, opened: ["2": 35], now: 100)?.lastDone == 40)
        #expect(list.plan(since: 0, opened: ["1": 35], now: 100)?.done == 1)
    }

    @Test("What is left of an earlier request does not count, as soon as there are steps for this one")
    func leftovers() {
        var list = list([("1", 10, 20), ("2", 10, nil), ("3", 10, nil)])
        #expect(list.plan(since: 1000, now: 1001) == plan(1, of: 3, began: 10, lastDone: 20))
        for id in ["4", "5"] { list.open(id, at: 1010) }
        #expect(
            list.plan(since: 1000, now: 1011) == plan(0, of: 2, began: 1010, lastDone: 1010))
        list.close("4", at: 1020)
        #expect(
            list.plan(since: 1000, now: 1021) == plan(1, of: 2, began: 1010, lastDone: 1020))
        list.close("5", at: 1030)
        #expect(list.plan(since: 1000, now: 1031) == nil)
    }

    @Test("When somebody goes on with it, all of it counts, and the pace is that since then")
    func goingOn() {
        var list = list([("1", 10, 20), ("2", 10, nil), ("3", 10, nil), ("4", 1010, nil)])
        list.close("2", at: 1060)
        #expect(
            list.plan(since: 1000, now: 1061)
                == plan(2, of: 4, began: 1000, lastDone: 1060, doneBefore: 1))
        #expect(list.plan(since: 1000, now: 1061)?.secondsPerStep(now: 1060) == 60)
        // The same when the user has only approved it.
        var approved = self.list([("1", 10, nil), ("2", 10, nil)])
        approved.close("1", at: 5060)
        #expect(
            approved.plan(since: 5000, now: 5061)
                == plan(1, of: 2, began: 5000, lastDone: 5060))
    }

    @Test("Whoever adds something in the middle of the work does not begin anew")
    func interjection() {
        // A step takes a minute, and the user adds something half a minute after the second one.
        var list = list([("1", 10, 70), ("2", 10, 130), ("3", 10, nil), ("4", 165, nil)])
        #expect(list.plan(since: 160, now: 166) == plan(2, of: 4, began: 10, lastDone: 130))
        list.close("3", at: 190)
        #expect(list.plan(since: 160, now: 191) == plan(3, of: 4, began: 10, lastDone: 190))
        // As long as nothing of the old ones is done, they are only at hand for some minutes.
        let stale = self.list([("1", 10, 70), ("2", 10, 130), ("3", 10, nil), ("4", 165, nil)])
        #expect(stale.plan(since: 160, now: 900) == plan(0, of: 1, began: 165, lastDone: 165))
    }

    @Test("A usage limit in the middle of the work leaves the pace as it was")
    func usageLimit() {
        var list = list([("1", 10, 70), ("2", 10, 130), ("3", 10, nil), ("4", 10, nil)])
        let breaks = [Break(began: 150, ended: 7000, isIdle: true)]
        let plan = { (now: Double) in list.plan(since: 0, breaks: breaks, now: now) }
        #expect(plan(7010)?.secondsPerStep(now: 7010) == 60)
        #expect(plan(7010)?.secondsLeft(now: 7010) == 90)
        #expect(plan(7010)?.level(now: 7010) == .good)
        list.close("3", at: 7040)
        #expect(plan(7050)?.done == 3)
        #expect(plan(7050)?.pace == .init(done: 3, seconds: 180, changes: 3))
        #expect(list.plan(since: 0, now: 7050)?.secondsPerStep(now: 7050) == 2343.0 + 1.0 / 3)
        // The user has asked for something new when it had reset, and Claude goes on with the list.
        let later = list.plan(since: 7000, breaks: breaks, now: 7050)
        #expect(later?.pace == .init(done: 1, seconds: 40, changes: 1))
        // One that comes after a longer break does not make that any shorter.
        let resumed = self.list([("1", 10, 70), ("2", 10, 5060), ("3", 10, nil)])
        let next = [Break(began: 5100, ended: 11_000, isIdle: true)]
        #expect(
            resumed.plan(since: 5000, breaks: next, now: 11_010)?.pace
                == .init(done: 1, seconds: 60, changes: 1))
    }

    @Test("Whether somebody goes on with a list is measured without a limit in between")
    func usageLimitAndLeftovers() {
        // One step a minute, and then something was added in the request that the limit has stopped.
        let list = list([("1", 10, 70), ("2", 10, 130), ("3", 10, nil), ("4", 7010, nil)])
        let breaks = [Break(began: 150, ended: 7000, isIdle: true)]
        let plan = { (breaks: [Break], now: Double) in
            list.plan(since: 140, breaks: breaks, now: now)
        }
        #expect(plan(breaks, 7020)?.total == 4)
        #expect(plan([], 7020)?.total == 1)
        // A limit among the steps before a message does not make those slower, by which a longer pause is told.
        let former = self.list([("1", 10, 70), ("2", 10, 7130), ("3", 10, nil)])
        var later = former
        later.close("3", at: 9060)
        later.open("4", at: 9000)
        let rest = [Break(began: 80, ended: 7080, isIdle: true)]
        #expect(
            later.plan(since: 9000, breaks: rest, now: 9061)?.pace
                == .init(done: 1, seconds: 60, changes: 1))
        #expect(later.plan(since: 9000, now: 9061)?.pace.done == 3)
    }

    @Test("A list on which everything was done is over, and so is every one before the last")
    func finishedLists() {
        let finished = list([("1", 10, 20), ("2", 10, 100), ("3", 115, nil)])
        #expect(
            finished.plan(since: 110, now: 116) == plan(0, of: 1, began: 115, lastDone: 115))
        #expect(list([("1", 10, 20)]).plan(since: 110, now: 116) == nil)
        let third = list([("1", 1, 5), ("2", 10, 12), ("3", 10, 1010), ("4", 10, nil)])
        #expect(
            third.plan(since: 1000, now: 1011)
                == plan(2, of: 3, began: 1000, lastDone: 1010, doneBefore: 1))
        // Nobody knows when the request has begun.
        #expect(
            third.plan(since: nil, now: 1011) == plan(2, of: 3, began: 10, lastDone: 1010))
    }

    @Test("A step that somebody has taken off the list does not count, but one that was added later under its ID does")
    func droppedSteps() {
        let list = list([("1", 10, 20), ("2", 10, 20), ("3", 10, nil)])
        #expect(list.plan(since: 0, dropped: ["2": 9, "x": 30], now: 40)?.total == 3)
        #expect(list.plan(since: 0, dropped: ["2": 30], now: 40) == plan(1, of: 2, began: 10, lastDone: 20))
        #expect(list.plan(since: 0, dropped: ["3": 30], now: 40) == nil)
    }

    @Test("Hooks can overtake each other, and a list can begin with the first ID again")
    func order() {
        var list = StepList()
        list.close("1", at: 20)
        list.open("1", at: 19)
        list.open("2", at: 19)
        #expect(list.plan(since: 0, now: 21) == plan(1, of: 2, began: 19, lastDone: 20))
        list.open("1", at: 30)
        #expect(list.plan(since: 0, now: 31)?.done == 0)
        // One that nobody has heard of before was on the list, too.
        list.close("7", at: 40)
        #expect(list.plan(since: 0, now: 41) == plan(1, of: 3, began: 19, lastDone: 40))
    }

    @Test("Of thousands of steps, the last ones are remembered")
    func limit() {
        var list = StepList()
        for id in 0..<1005 { list.open("\(id)", at: Double(id)) }
        #expect(list.plan(since: 0, now: 2000)?.total == 1000)
        list.close("5", at: 2000)
        #expect(list.plan(since: 0, now: 2000)?.pace.seconds == 1995)
    }
}
