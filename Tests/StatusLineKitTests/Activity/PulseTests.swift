import Foundation
import Testing

@testable import StatusLineKit

struct PulseTests {
    private let folder: TemporaryFolder
    private let board: PulseBoard
    private let now = 1_800_000_000.0

    init() throws {
        folder = try TemporaryFolder()
        board = PulseBoard(folder: folder.url.appending(path: "pulses"))
    }

    private func pulse(_ session: String, at time: Double, agents: Int = 0, tokens: Int = 0, isWorking: Bool = false)
        -> Pulse
    {
        var pulse = Pulse(session: session, time: time)
        (pulse.agentsRunning, pulse.tokensPerMinute, pulse.isWorking) = (agents, tokens, isWorking)
        return pulse
    }

    @Test("Every session sees what all of them come to")
    func total() {
        #expect(
            board.add(pulse("a", at: now, agents: 2, tokens: 5, isWorking: true), in: 7)
                == .init(sessions: 1, working: 1, agentsRunning: 2, tokensPerMinute: 5))
        #expect(
            board.add(pulse("b", at: now + 1, agents: 1, tokens: 7), in: 7)
                == .init(sessions: 2, working: 1, agentsRunning: 3, tokensPerMinute: 12))
        #expect(
            board.add(pulse("a", at: now + 2), in: 7)
                == .init(sessions: 2, working: 0, agentsRunning: 1, tokensPerMinute: 7))
    }

    @Test("Two windows with the same session count as one, but each spends for itself")
    func twoWindows() {
        var totals: [PulseBoard.Total] = []
        for step in 0...7 {
            // The first one has cost much more, and only the second one goes on.
            for (process, cost) in [(7, 300.0), (8, 1 + Double(step) / 100)] as [(Int32, Double)] {
                var new = pulse("a", at: now + Double(step) * 10, agents: 2, tokens: 9, isWorking: process == 8)
                new.take(cost: cost, after: board.pulse(of: "a", in: process))
                totals.append(board.add(new, in: process))
            }
        }
        #expect(board.pulse(of: "a", in: 7)?.dollarsPerHour == 0)
        #expect(totals.allSatisfy { $0.sessions == 1 && $0.agentsRunning == 2 && $0.tokensPerMinute == 9 })
        #expect(totals.last?.working == 1)
        #expect(abs((totals.last?.dollarsPerHour ?? 0) - 3.6) < 0.001)
        #expect(board.add(pulse("b", at: now + 71, agents: 1, tokens: 1), in: 7).sessions == 2)
    }

    @Test("A session that says nothing for a while is closed, and its file goes after a day")
    func closedSessions() throws {
        _ = board.add(pulse("a", at: now), in: 7)
        #expect(board.add(pulse("b", at: now + 89), in: 7).sessions == 2)
        #expect(board.add(pulse("b", at: now + 91), in: 7).sessions == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: board.folder.path).count == 2)
        _ = board.add(pulse("b", at: now + 86_401), in: 7)
        #expect(try FileManager.default.contentsOfDirectory(atPath: board.folder.path).count == 1)
    }

    @Test("Numbers that cannot be true are left out, so that no sum of them is too large")
    func impossibleNumbers() {
        for (index, tokens) in [Int.max, .max, .min, 1_000_000_000_000_000].enumerated() {
            _ = board.add(pulse("bad \(index)", at: now, tokens: tokens), in: 7)
        }
        _ = board.add(pulse("agents", at: now, agents: .max), in: 7)
        for index in 0..<20 { _ = board.add(pulse("\(index)", at: now, tokens: 1_000_000_000_000), in: 7) }
        #expect(board.add(pulse("a", at: now), in: 7) == .init(sessions: 21, tokensPerMinute: 20_000_000_000_000))
    }

    @Test("Whatever else lies in the folder is left alone")
    func otherFiles() throws {
        _ = board.add(pulse("a", at: now), in: 7)
        for name in ["notes.txt", "damaged.json"] { try Data("{".utf8).write(to: board.folder.appending(path: name)) }
        #expect(board.add(pulse("a", at: now), in: 7).sessions == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: board.folder.path).count == 3)
        let nowhere = PulseBoard(folder: URL(filePath: "/dev/null/x"))
        #expect(nowhere.add(pulse("a", at: now, tokens: 3), in: 7) == .init(sessions: 1, tokensPerMinute: 3))
    }

    /// The pulse of a session that has cost so much at these seconds.
    private func costs(_ costs: [(time: Double, dollars: Double)]) -> Pulse {
        costs.reduce(Pulse(session: "a", time: now)) { former, cost in
            var pulse = Pulse(session: "a", time: now + cost.time)
            pulse.take(cost: cost.dollars, after: former)
            return pulse
        }
    }

    @Test("An hour costs what the last ten minutes have, once there is a minute to go by")
    func dollarsPerHour() throws {
        #expect(costs([(0, 5)]).dollarsPerHour == nil)
        #expect(costs([(0, 5), (59, 6)]).dollarsPerHour == nil)
        #expect(try abs(#require(costs([(0, 5), (60, 6)]).dollarsPerHour) - 60) < 0.001)
        #expect(costs([(0, 5), (600, 5)]).dollarsPerHour == 0)
        // Two dollars in the first minute, and nothing in the ten minutes after that.
        let idle = costs([(0, 5), (60, 7)] + stride(from: 70, through: 700, by: 10).map { ($0, 7) })
        #expect(idle.dollarsPerHour == 0)
    }

    @Test("However often a session refreshes, it remembers few moments")
    func fewMoments() {
        let steady = costs(stride(from: 0, through: 3000, by: 10).map { ($0, $0 / 100) })
        #expect(steady.costs.count <= 23)
        #expect(abs((steady.dollarsPerHour ?? 0) - 36) < 0.001)
    }

    @Test("After a night, an hour costs what the minutes since then have")
    func afterABreak() throws {
        let morning = 30_000.0
        #expect(costs([(0, 5), (60, 6), (morning, 6)]).dollarsPerHour == nil)
        let pulse = costs([(0, 5), (60, 6), (morning, 6), (morning + 62, 7)])
        #expect(try abs(#require(pulse.dollarsPerHour) - 3600 / 62) < 0.001)
    }

    @Test("A session that begins to count anew is measured anew")
    func newCount() {
        let pulse = costs([(0, 50), (300, 60), (310, 0.5), (400, 1.5)])
        #expect(abs((pulse.dollarsPerHour ?? 0) - 40) < 0.001)
    }

    @Test("All sessions together cost what each of them does")
    func totalCost() {
        for session in ["a", "b"] {
            var first = Pulse(session: session, time: now - 100)
            first.take(cost: 1, after: nil)
            _ = board.add(first, in: 7)
        }
        var total: PulseBoard.Total?
        for session in ["a", "b"] {
            var next = Pulse(session: session, time: now)
            next.take(cost: 2, after: board.pulse(of: session, in: 7))
            total = board.add(next, in: 7)
        }
        #expect(abs((total?.dollarsPerHour ?? 0) - 72) < 0.001)
    }
}
