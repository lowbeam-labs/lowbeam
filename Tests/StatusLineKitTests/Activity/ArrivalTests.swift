import Testing

@testable import StatusLineKit

struct ArrivalTests {
    private func request(running: Double, _ past: [Double]...) -> Arrival? {
        Arrival.expected([(.request, [running], past)])
    }

    @Test("Something is done by the time that three of four earlier ones were done, which had taken as long by then")
    func similar() {
        let past = [60, 120, 600, 1200, 1800, 2400, 3000.0]
        #expect(request(running: 0, past) == .expected(in: 2400, .similar(.request, 6, of: 7), .good))
        #expect(request(running: 700, past) == .expected(in: 1700, .similar(.request, 3, of: 4), .good))
        #expect(request(running: 1200, past) == .expected(in: 1800, .similar(.request, 3, of: 3), .good))
    }

    @Test("The first list with enough of them counts, and with too few in all of them it is a rough guess")
    func samples() {
        let all = [100, 200, 300, 400.0]
        #expect(request(running: 10, [20, 30, 40], all) == .expected(in: 30, .similar(.request, 3, of: 3), .good))
        #expect(request(running: 10, [20, 30], all) == .expected(in: 290, .similar(.request, 3, of: 4), .good))
        // Two of four took longer, so nobody can say that it is late.
        #expect(request(running: 250, [], all) == .expected(in: 750, .guess(.little), .warning))
        #expect(request(running: 5, [], []) == .expected(in: 180, .guess(.nothing), .warning))
        // Two are too few to say anything about others.
        #expect(request(running: 5, [], [9, 9]) == .expected(in: 180, .guess(.nothing), .warning))
        #expect(
            Arrival.expected([(.agent, [0], [])]) == .expected(in: 180, .guess(.nothing), .warning))
    }

    @Test("It is late once three of four were done by now")
    func levels() {
        let past = (1...12).map { Double($0) * 100 }
        // Three of twelve are left, and then two.
        for (running, level) in [
            (0, Level.good), (899, .good), (900, .good), (901, .good), (999, .good), (1000, .warning), (1200, .warning),
        ] {
            guard case .expected(_, _, let found) = request(running: Double(running), past) else {
                return #expect(Bool(false))
            }
            #expect(found == level)
        }
        let more = past + [50, 60, 70, 80]
        #expect(request(running: 850, more) == .expected(in: 250, .similar(.request, 3, of: 4), .good))
        #expect(request(running: 950, more) == .expected(in: 250, .similar(.request, 3, of: 3), .warning))
    }

    @Test("The fewer there are to compare with, the less anybody claims, and only among many it is far too late")
    func comparison() {
        // So many of so many took longer.
        let guess = { (longer: Int, count: Int) -> [String] in
            let past = (0..<count).map { $0 < longer ? 900.0 : 10 }
            guard case .expected(300, .guess(let comparison), let level) = request(running: 100, [], past) else {
                return []
            }
            return ["\(comparison)", "\(level)"]
        }
        #expect(guess(0, 0) == ["nothing", "warning"] && guess(2, 2) == ["nothing", "warning"])
        #expect(guess(2, 3) == ["little", "warning"] && guess(1, 3) == ["little", "warning"])
        #expect(guess(0, 3) == ["enough", "warning"] && guess(2, 10) == ["little", "warning"])
        #expect(guess(2, 11) == ["enough", "warning"] && guess(0, 18) == ["enough", "warning"])
        #expect(guess(0, 19) == ["enough", "critical"] && guess(1, 38) == ["enough", "warning"])
        #expect(guess(1, 39) == ["enough", "critical"] && guess(2, 200) == ["enough", "critical"])
        // The largest list says it, wherever it stands.
        let few = Array(repeating: 10.0, count: 3)
        let many = few + Array(repeating: 10.0, count: 20)
        for past in [[few, many], [many, few]] {
            #expect(
                Arrival.expected([(.agent, [100], past)]) == .expected(in: 300, .guess(.enough), .critical))
        }
    }

    @Test("Slower than usual is what one in four took, and much slower what one in twenty did, with this one")
    func lateness() {
        for (longer, level) in [
            (2, Level.critical), (3, .critical), (9, .critical), (10, .warning), (49, .warning), (50, .good),
        ] {
            let past = (0..<200).map { $0 < longer ? 900.0 : 10 }
            guard case .expected(_, _, let found) = request(running: 100, [], past) else {
                return #expect(Bool(false))
            }
            #expect(found == level, "\(longer)")
        }
    }

    @Test("Whoever waits for several waits for the last one")
    func several() {
        let past = [100, 200, 300, 400.0]
        #expect(
            Arrival.expected([(.agent, [250, 0], [past])])
                == .expected(in: 750, .guess(.little), .warning))
        #expect(
            Arrival.expected([(.command, [0, 90], [past])])
                == .expected(in: 300, .similar(.command, 3, of: 4), .good))
        #expect(Arrival.expected([(.agent, [], [past])]) == nil)
        #expect(Arrival.expected([]) == nil)
        // Of agents and commands at the same time, too.
        let both = { (agent: Double, command: Double) in
            Arrival.expected([(.agent, [agent], [past]), (.command, [command], [[10, 20, 30]])])
        }
        #expect(both(0, 0) == .expected(in: 300, .similar(.agent, 3, of: 4), .good))
        #expect(both(0, 3600) == .expected(in: 10_800, .guess(.enough), .warning))
    }

    @Test("Nothing is known about what has gone on for longer than nearly all others")
    func isKnown() {
        #expect(Arrival.isKnown(running: 99, past: [[], [100, 200, 300]]))
        #expect(!Arrival.isKnown(running: 100, past: [[], [100, 200, 300]]))
        #expect(!Arrival.isKnown(running: 0, past: []))
    }
}
