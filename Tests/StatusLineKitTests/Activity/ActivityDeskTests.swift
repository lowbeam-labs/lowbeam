import Foundation
import Testing

@testable import StatusLineKit

struct ActivityDeskTests {
    private final class Asked {
        var histories: [(session: String, file: String, end: UInt64)] = []
        /// For how many seconds the Mac was asleep, and when the processes were started that are running.
        var asleep = 500.0
        var started: [Int32: Double] = [7: Talk.start - 9]
    }

    private let folder: TemporaryFolder
    private let desk: ActivityDesk
    private let asked = Asked()
    private var talk: String { folder.url.appending(path: "s.jsonl").path }

    init() throws {
        folder = try TemporaryFolder()
        desk = ActivityDesk(
            cache: Cache(folder: folder.url.appending(path: "sessions")),
            board: PulseBoard(folder: folder.url.appending(path: "pulses")),
            requests: DurationLog(file: folder.url.appending(path: "turns/turns.json")),
            commands: DurationLog(file: folder.url.appending(path: "commands/commands.json")),
            calendar: Scenario.calendar, process: 7, processStart: { [asked] in asked.started[$0] },
            asleep: { [asked] in asked.asleep }, ask: { [asked] in asked.histories.append(($0, $1, $2)) })
    }

    private func write(_ lines: [String], to file: String? = nil) throws {
        let url = URL(filePath: file ?? talk)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url) }
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Talk.data(lines))
        try handle.close()
    }

    /// Makes a file one that was last written to at this second.
    private func touch(_ file: String, at second: Double) throws {
        let date = Date(timeIntervalSince1970: Talk.start + second)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file)
    }

    private func agentFile(_ id: String) -> String { folder.url.appending(path: "s/subagents/agent-\(id).jsonl").path }

    private func look(
        at second: Double, goal: Goal? = nil, fields: String = "", in process: Int32 = 7
    ) throws -> Activity {
        let json = #"{"session_id": "s", "transcript_path": "\#(talk)"\#(fields)}"#
        let input = try #require(StatusInput(json: Data(json.utf8)))
        var desk = desk
        desk.process = process
        return try #require(desk.activity(of: input, goal: goal, now: Date(timeIntervalSince1970: Talk.start + second)))
    }

    /// Most looks are for the window of process 7.
    private func hook(_ name: String, _ fields: String = "", at second: Double, in process: Int32 = 7) throws {
        let json = #"{"session_id": "s", "hook_event_name": "\#(name)"\#(fields.isEmpty ? "" : ", " + fields)}"#
        let event = try #require(HookEvent(json: Data(json.utf8)))
        desk.record.record(event, at: Date(timeIntervalSince1970: Talk.start + second), in: process)
    }

    /// Requests that took so many seconds, one right after the other. The first begins with the conversation.
    private func requests(_ lengths: [Double]) -> [String] {
        lengths.indices.flatMap { index in
            let start = lengths[..<index].reduce(0, +)
            return [
                Talk.prompt("Go", at: start), Talk.answer("r\(index)", at: start + lengths[index], stop: "end_turn"),
            ]
        }
    }

    @Test("Without a session nobody can say anything, and a new one has done nothing yet")
    func newSession() throws {
        let nobody = try #require(StatusInput(json: Data("{}".utf8)))
        #expect(desk.activity(of: nobody, goal: nil, now: .now) == nil)
        let activity = try look(at: 0)
        #expect(activity == Activity(totals: ConversationTotals()))
        #expect(asked.histories.isEmpty)
    }

    @Test("Hooks and files together say what goes on")
    func atWork() throws {
        try write([
            Talk.prompt("Go", at: 0),
            Talk.answer("m1", Talk.use("Bash", "t1", #"{"description": "Build"}"#), at: 30, context: 2990),
        ])
        try hook("SubagentStart", #""agent_id": "a""#, at: 40)
        try hook("SubagentStart", #""agent_id": "b""#, at: 45)
        try write([Talk.answer("x1", at: 50, context: 5990)], to: agentFile("a"))
        try write([Talk.answer("y1", at: 50, context: 8990)], to: agentFile("b"))

        var activity = try look(at: 60)
        #expect(activity.work == .tool("Build", others: 0, since: Talk.start + 30))
        #expect(activity.agentsRunning == 2)
        #expect(activity.longestAgent == 20)
        // All of that was in the first minute.
        #expect(activity.tokensPerMinute == 18_000)
        #expect(activity.latency == 30)
        #expect(activity.everywhere == .init(sessions: 1, working: 1, agentsRunning: 2, tokensPerMinute: 18_000))
        #expect(activity.agentsDone == 0)

        try hook("SubagentStop", #""agent_id": "a", "background_tasks": [{"id": "b", "type": "subagent"}]"#, at: 100)
        try write([Talk.notification([("b", "failed")], at: 110)])
        try hook("SubagentStop", #""agent_id": "b", "background_tasks": []"#, at: 111)
        activity = try look(at: 120)
        #expect(activity.agentsRunning == 0)
        #expect(activity.agentsDone == 1)
        #expect(activity.agentsFailed == 1)
        #expect(activity.longestAgent == nil)
        try write([Talk.answer("m2", at: 650, context: 32_990)])
        #expect(try look(at: 1030).contextGrowth == 30)
    }

    @Test("Between two turns, it goes on in the background or waits for the user")
    func betweenTurns() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.launch("x", at: 30), Talk.answer("m1", at: 30, stop: "end_turn"),
            Talk.turn(at: 31),
        ])
        let end = Talk.start + 30
        #expect(try look(at: 40).work == .waiting(since: end))
        #expect(try look(at: 40).everywhere.working == 0)
        #expect(try look(at: 40).arrival == .over(.completed, at: end, took: 30))
        #expect(try look(at: 900).arrival == .over(.completed, at: end, took: 30))

        try hook("Stop", #""background_tasks": [{"id": "x", "type": "shell", "description": "Test the app"}]"#, at: 32)
        #expect(try look(at: 40).work == .background("Test the app", others: 0, since: end))
        // It can be a server that never ends.
        #expect(try look(at: 40).everywhere.working == 0)
        #expect(try look(at: 100).arrival == .expected(in: 210, .guess(.nothing), .warning))

        try hook("Stop", #""background_tasks": [{"id": "a", "type": "subagent"}]"#, at: 33)
        #expect(try look(at: 40).work == .agents(since: end))
        #expect(try look(at: 40).everywhere.working == 1)
        // It is 22:13:20 when this starts.
        try hook("Stop", #""background_tasks": [], "session_crons": [{"schedule": "15 22 * * *"}]"#, at: 34)
        #expect(try look(at: 40).work == .scheduled(since: end))
        #expect(try look(at: 40).arrival == .round(.init(time: Talk.start + 100, delay: 0)))
    }

    @Test("A request that is done says how long it took, also when its last answer has two parts")
    func twoParts() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Bash", "t1"), at: 30),
            Talk.result(of: "t1", at: 1700),
            Talk.answer("m2", #"{"type":"thinking","thinking":""}"#, at: 1798, stop: "end_turn"),
            Talk.answer("m2", Talk.text("Done."), at: 1800, stop: "end_turn"), Talk.turn(at: 1801),
        ])
        #expect(try look(at: 1900).arrival == .over(.completed, at: Talk.start + 1800, took: 1800))
        #expect(try look(at: 1900).work == .waiting(since: Talk.start + 1800))
    }

    @Test("A small question after a request that was cut off long ago is not that request")
    func afterACut() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Bash", "t1"), at: 30)])
        try hook("SessionStart", #""source": "resume""#, at: 72_000)
        try write([Talk.compaction(at: 72_010)])
        #expect(try look(at: 72_020).work == .waiting(since: Talk.start + 30))
        try write([Talk.prompt("What is 2 + 2?", at: 72_100)])
        #expect(try look(at: 72_105).arrival == .expected(in: 180, .guess(.nothing), .warning))
    }

    @Test("After an interruption, nobody waits for what was running before it")
    func interruption() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 30, stop: "end_turn")])
        try hook("Stop", #""background_tasks": [{"id": "x", "type": "shell", "description": "Test the app"}]"#, at: 31)
        try write([Talk.prompt("More", at: 50), Talk.interruption(at: 60)])
        #expect(try look(at: 61).work == .waiting(since: Talk.start + 60))
        #expect(try look(at: 61).arrival == .over(.interrupted, at: Talk.start + 60, took: 10))
    }

    @Test("An agent that has said its last word is done, also when no hook has heard of its end")
    func lastWord() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5, stop: "end_turn")])
        try hook("SubagentStart", #""agent_id": "a""#, at: 3)
        try write([Talk.prompt("Look", at: 3), Talk.answer("x1", at: 50, stop: "end_turn")], to: agentFile("a"))
        #expect(try look(at: 60).agentsRunning == 1)
        let activity = try look(at: 81)
        #expect(activity.agentsRunning == 0)
        #expect(activity.agentsDone == 1)
        #expect(activity.work == .waiting(since: Talk.start + 5))
    }

    @Test("An agent that was interrupted has failed at once, also in a session with a teammate that is idle")
    func interruptedAgent() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Agent", "t1"), at: 5)])
        try hook("SubagentStart", #""agent_id": "a""#, at: 6)
        try write([Talk.prompt("Look", at: 6)], to: agentFile("a"))
        #expect(try look(at: 20).agentsRunning == 1)
        // This is all that says so: no hook hears of its end.
        try write([Talk.interruption(at: 30)], to: agentFile("a"))
        try write([Talk.interruption(at: 30)])
        var activity = try look(at: 31)
        #expect(activity.work == .waiting(since: Talk.start + 30))
        #expect(activity.arrival == .over(.interrupted, at: Talk.start + 30, took: 30))
        #expect((activity.agentsRunning, activity.agentsFailed, activity.agentsDone) == (0, 1, 0))
        // With a teammate around, no list says who else is at work.
        try write([Talk.prompt("More", at: 40), Talk.answer("m2", at: 50, stop: "end_turn")])
        try hook(
            "Stop", #""background_tasks": [{"id": "t1", "type": "teammate", "description": "View"}]"#, at: 51)
        activity = try look(at: 90)
        #expect(activity.work == .waiting(since: Talk.start + 50))
        #expect((activity.agentsRunning, activity.agentsFailed, activity.agentsDone) == (0, 1, 0))
    }

    @Test("An agent that the user stops has failed, until it is started once more")
    func stoppedAgent() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5, stop: "end_turn")])
        try hook("SubagentStart", #""agent_id": "a""#, at: 3)
        try write([Talk.prompt("Look", at: 3)], to: agentFile("a"))
        #expect(try look(at: 20).work == .agents(since: Talk.start + 5))
        try write([Talk.queued(Talk.notification([("a", "killed")], at: 30))])
        var activity = try look(at: 31)
        #expect(activity.work == .waiting(since: Talk.start + 5))
        #expect((activity.agentsRunning, activity.agentsFailed, activity.agentsDone) == (0, 1, 0))
        try hook("SubagentStart", #""agent_id": "a""#, at: 40)
        activity = try look(at: 41)
        #expect((activity.agentsRunning, activity.agentsFailed, activity.agentsDone) == (1, 0, 0))
    }

    @Test("Between the last word of an agent and the hook that tells of it, nobody says that it has failed")
    func reportedAgent() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5, stop: "end_turn")])
        try hook("SubagentStart", #""agent_id": "a""#, at: 3)
        try write([Talk.prompt("Look", at: 3), Talk.answer("x1", at: 30, stop: "end_turn")], to: agentFile("a"))
        try write([Talk.notification([("a", "completed")], at: 30)])
        let activity = try look(at: 31)
        #expect((activity.agentsRunning, activity.agentsFailed, activity.agentsDone) == (0, 0, 1))
    }

    @Test("An agent that has not written anything for an hour was cut off, and one that has only begun is at work")
    func silentAgent() throws {
        try write([Talk.prompt("Go", at: 0)])
        for agent in ["a", "b", "c"] { try hook("SubagentStart", #""agent_id": "\#(agent)""#, at: 3) }
        for (agent, time) in [("a", 0.0), ("b", 100.0)] {
            try write([Talk.prompt("Look", at: time)], to: agentFile(agent))
            try touch(agentFile(agent), at: time)
        }
        #expect(try look(at: 3600).agentsRunning == 3)
        let activity = try look(at: 3601)
        #expect((activity.agentsRunning, activity.agentsFailed, activity.agentsDone) == (2, 1, 0))
    }

    @Test("Teammates are at work until they have ended, whatever the lists say, and nobody waits for idle ones")
    func teammates() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 30, stop: "end_turn")])
        try hook("SubagentStart", #""agent_id": "aview-1", "agent_type": "view""#, at: 10)
        try write([Talk.prompt("Look", at: 10)], to: agentFile("aview-1"))
        let list = #""background_tasks": [{"id": "t1", "type": "teammate", "description": "View"}]"#
        try hook("Stop", list, at: 31)
        var activity = try look(at: 40)
        #expect(activity.agentsRunning == 1)
        #expect(activity.agentsFailed == 0)
        #expect(activity.work == .agents(since: Talk.start + 30))
        try hook("SubagentStop", #""agent_id": "aview-1", "agent_type": "view", "# + list, at: 50)
        activity = try look(at: 60)
        #expect(activity.agentsRunning == 0)
        #expect(activity.agentsDone == 1)
        #expect(activity.work == .waiting(since: Talk.start + 30))
    }

    @Test("How long commands took is remembered, and one that goes on is compared with them")
    func commandTimes() throws {
        try write([Talk.prompt("Go", at: 0)])
        for (index, length) in [100, 200, 300, 400.0].enumerated() {
            try write([
                Talk.launch("c\(index)", at: 1), Talk.notification([("c\(index)", "completed")], at: 1 + length),
            ])
        }
        try write([Talk.launch("now", at: 1000), Talk.answer("m1", at: 1010, stop: "end_turn")])
        try hook("Stop", #""background_tasks": [{"id": "now", "type": "shell", "description": "Test"}]"#, at: 1011)
        #expect(try look(at: 1050).arrival == .expected(in: 250, .similar(.command, 3, of: 4), .good))
        #expect(desk.commands.entries.map(\.seconds) == [100, 200, 300, 400])
        #expect(desk.requests.entries.map(\.seconds) == [1010])
    }

    @Test("A usage limit in the middle of the work neither sets Claude to work nor slows it down")
    func limit() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for id in 1...4 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 10) }
        try hook("TaskCompleted", #""task_id": "1""#, at: 70)
        try hook("TaskCompleted", #""task_id": "2""#, at: 130)
        let plan = Plan(
            done: 2, total: 4, unit: "steps", began: Talk.start + 10, lastDone: Talk.start + 130, changes: 2)
        #expect(try look(at: 140).arrival == .expected(in: 110, .plan(plan, each: 60), .good))
        try write([Talk.refusal(at: 150), Talk.wait(at: 150)])
        try hook("StopFailure", #""error": "rate_limit""#, at: 150)
        try write([Talk.filed(Talk.notification([("b", "completed")], at: 900))])
        for second in [151, 901, 2860.0] {
            let activity = try look(at: second)
            #expect(activity.work == .paused(.limit, since: Talk.start + 150))
            #expect(activity.arrival == .pause(until: Talk.start + 2800))
            #expect(activity.everywhere.working == 0)
        }
        try write([Talk.continuation(at: 2870)])
        let activity = try look(at: 2880)
        #expect(activity.work == .thinking(since: Talk.start + 2870))
        #expect(activity.everywhere.working == 1)
        var idle = plan
        idle.idle = 2720
        #expect(activity.arrival == .expected(in: 90, .plan(idle, each: 60), .good))
    }

    @Test("A question in the middle of the work does not slow it down, however long the answer takes")
    func questionInTheMiddle() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for id in 1...4 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 10) }
        try hook("TaskCompleted", #""task_id": "1""#, at: 70)
        try write([Talk.answer("m2", Talk.use("AskUserQuestion", "t1"), at: 80), Talk.result(of: "t1", at: 4080)])
        var plan = Plan(
            done: 1, total: 4, unit: "steps", began: Talk.start + 10, lastDone: Talk.start + 70, changes: 1)
        plan.idle = 4000
        #expect(try look(at: 4090).arrival == .expected(in: 160, .plan(plan, each: 60), .good))
        try hook("TaskCompleted", #""task_id": "2""#, at: 4100)
        (plan.done, plan.lastDone, plan.idle) = (2, Talk.start + 4100, 0)
        plan.pace = .init(done: 2, seconds: 90, changes: 2)
        #expect(try look(at: 4110).arrival == .expected(in: 80, .plan(plan, each: 45), .good))
    }

    /// How many seconds each step takes, as the line says it, and in which color.
    private func pace(at second: Double, goal: Goal? = nil) throws -> (each: Int, level: Level)? {
        guard case .expected(_, .plan(_, let each), let level) = try look(at: second, goal: goal).arrival else {
            return nil
        }
        return (Int(each.rounded()), level)
    }

    private func steps(_ steps: ClosedRange<Int>, addedAt second: Double) throws {
        for step in steps { try hook("TaskCreated", #""task_id": "\#(step)""#, at: second) }
    }

    private func done(_ step: Int, at second: Double) throws {
        try hook("TaskCompleted", #""task_id": "\#(step)""#, at: second)
    }

    @Test("Steps that are ticked off together after a question took as long as the work before it")
    func burst() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        try steps(1...6, addedAt: 10)
        try write([Talk.answer("m2", Talk.use("AskUserQuestion", "q"), at: 300), Talk.result(of: "q", at: 900)])
        try write([Talk.answer("m3", Talk.use("Bash", "b"), at: 905)])
        for (step, second) in [(1, 1800.0), (2, 1800.2), (3, 1800.4)] { try done(step, at: second) }
        // 1190 seconds of work for three steps.
        let pace = try #require(try pace(at: 1803))
        #expect((pace.each, pace.level) == (397, .good))
    }

    @Test("What a team has done while its lead waited for it still counts when the user says something")
    func team() throws {
        let tasks = #""background_tasks": [{"id": "a", "type": "subagent"}]"#
        let end = { (id: String, second: Double) in
            [Talk.answer(id, at: second, stop: "end_turn"), Talk.turn(agents: 1, at: second)]
        }
        try write([Talk.prompt("Start the team", at: 0), Talk.answer("m1", at: 5)])
        try steps(1...20, addedAt: 10)
        try hook("SubagentStart", #""agent_id": "a", "agent_type": "general""#, at: 20)
        try write(end("m2", 60))
        try hook("Stop", tasks, at: 60)
        for step in 1...8 { try done(step, at: 60 + 600 * Double(step)) }
        #expect(try look(at: 5190).work == .agents(since: Talk.start + 60))
        #expect(try pace(at: 5190)?.each == 606)
        try write([Talk.prompt("How is it going?", at: 5200)] + end("m3", 5210))
        try hook("Stop", tasks, at: 5211)
        #expect(try pace(at: 5215)?.each == 606)
        try done(9, at: 5460)
        #expect(try pace(at: 5465)?.each == 606)
    }

    @Test("The night after the program was closed in the middle of a turn is no work")
    func closedInATurn() throws {
        let goal = Goal(quote: "3 of 12 files", unit: "files", messages: ["3 of 12 files"])
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.text("3 of 12 files"), at: 100),
            Talk.answer("m2", Talk.text("4 of 12 files") + "," + Talk.use("Bash", "b"), at: 200),
        ])
        try hook("SessionStart", #""source": "resume""#, at: 50_000)
        #expect(try look(at: 50_005).work == .waiting(since: Talk.start + 200))
        try write([Talk.prompt("Go on", at: 50_010), Talk.answer("m3", Talk.text("5 of 12 files"), at: 50_110)])
        #expect(try pace(at: 50_120, goal: goal)?.each == 100)
    }

    @Test("A limit resets at the same moment when the Mac has moved to another time zone")
    func limitOnAJourney() throws {
        try write([Talk.prompt("Go", at: 0), Talk.refusal(at: 200), Talk.wait(until: "3:30pm", at: 200)])
        for name in ["America/Los_Angeles", "America/New_York"] {
            var desk = desk
            desk.calendar.timeZone = try #require(TimeZone(identifier: name))
            let input = StatusInput(json: Data(#"{"session_id": "s", "transcript_path": "\#(talk)"}"#.utf8))
            let activity = desk.activity(
                of: try #require(input), goal: nil, now: Date(timeIntervalSince1970: Talk.start + 1000))
            #expect(activity?.arrival == .pause(until: Talk.start + 4600))
        }
    }

    @Test("The time in which a question waits for the user is not compared with other requests")
    func questionAndOtherRequests() throws {
        try write(requests([100, 200, 300, 400]))
        try write([
            Talk.prompt("Go", at: 1000), Talk.answer("m1", Talk.use("AskUserQuestion", "q"), at: 1020),
            Talk.result(of: "q", at: 5020),
        ])
        #expect(try look(at: 5050).arrival == .expected(in: 250, .similar(.request, 3, of: 4), .good))
        // It does not make this one longer for those that come later, either.
        try write([Talk.answer("m2", at: 5060, stop: "end_turn")])
        _ = try look(at: 5071)
        #expect(desk.requests.entries.last?.seconds == 60)
    }

    @Test("A limit in the middle does not slow down what Claude counts, either")
    func limitAndCounts() throws {
        let goal = Goal(quote: "2 of 12 files", unit: "files", messages: ["2 of 12 files"])
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.text("2 of 12 files"), at: 100),
            Talk.answer("m2", Talk.text("3 of 12 files"), at: 200), Talk.refusal(at: 210), Talk.wait(at: 210),
            Talk.continuation(at: 2870),
        ])
        let pace = try #require(try pace(at: 2900, goal: goal))
        #expect((pace.each, pace.level) == (100, .good))
    }

    @Test("What Claude has counted is measured without the breaks, too")
    func countsAroundABreak() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.text("2 of 12 files"), at: 100),
            Talk.answer("m2", Talk.text("3 of 12 files"), at: 200), Talk.answer("m3", at: 210, stop: "end_turn"),
            Talk.prompt("Go on", at: 9000), Talk.answer("m4", Talk.text("4 of 12 files"), at: 9090),
        ])
        let goal = Goal(quote: "2 of 12 files", unit: "files", messages: ["2 of 12 files"])
        let plan = Plan(
            done: 4, total: 12, unit: "files", pace: .init(done: 2, seconds: 200, changes: 2),
            lastDone: Talk.start + 9090, lastSaid: Talk.start + 9090)
        #expect(try look(at: 9090, goal: goal).arrival == .expected(in: 800, .plan(plan, each: 100), .good))
    }

    @Test("After a usage limit that nobody waits for, days can pass until a report comes in, and nobody works in them")
    func standstill() throws {
        for step in 1...4 { try hook("TaskCreated", #""task_id": "\#(step)""#, at: 1) }
        for (step, second) in [(1, 1000.0), (2, 2000)] {
            try hook("TaskCompleted", #""task_id": "\#(step)""#, at: second)
        }
        // An agent is at work by then, which the limit stops, too.
        let start = [
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("SendMessage", "s", #"{"to": "view"}"#), at: 1900),
            Talk.refusal(at: 2500),
        ]
        try write(start)
        #expect(try look(at: 400_000).work == .waiting(since: Talk.start + 2500))
        try write([Talk.messages([("view", nil)], at: 500_000), Talk.answer("m2", at: 500_010)])
        let plan = Plan(
            done: 2, total: 4, unit: "steps", pace: .init(done: 2, seconds: 1999, changes: 2),
            lastDone: Talk.start + 2000, idle: 497_500)
        #expect(plan.secondsPerStep(now: Talk.start + 500_100) == 999.5)
        #expect(try look(at: 500_100).arrival == .expected(in: 1399, .plan(plan, each: 999.5), .good))
        // The same when the first step is done after that.
        try hook("TaskCompleted", #""task_id": "3""#, at: 500_400)
        guard case .expected(let seconds, _, _) = try look(at: 500_400).arrival else {
            Issue.record("There is a step left")
            return
        }
        #expect(abs(seconds - 966) < 1)
    }

    @Test("A question makes the work pause until there is an answer")
    func question() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("AskUserQuestion", "t1"), at: 30)])
        #expect(try look(at: 40).work == .question(since: Talk.start + 30))
        #expect(try look(at: 40).arrival == .answer)
        #expect(try look(at: 40).everywhere.working == 0)
        try write([Talk.result(of: "t1", at: 50)])
        #expect(try look(at: 60).work == .thinking(since: Talk.start + 50))
    }

    @Test("A turn that was cut off does not go on when the session is taken up again")
    func cutOff() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Bash", "t1"), at: 30)])
        try hook("SessionStart", #""source": "startup""#, at: 40)
        #expect(try look(at: 41).work == .tool("running a command", others: 0, since: Talk.start + 30))
        try hook("SessionStart", #""source": "resume""#, at: 500)
        #expect(try look(at: 501).work == .waiting(since: Talk.start + 30))
        #expect(try look(at: 501).arrival == .over(.interrupted, at: Talk.start + 30, took: 30))
        // What is typed on the command line can be there before the program is.
        try write([Talk.prompt("Go on", at: 496)])
        #expect(try look(at: 511).work == .thinking(since: Talk.start + 496))
    }

    @Test("Agents that were cut off with the program have failed, and one that is started again has not")
    func cutOffAgents() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for agent in ["a", "b", "c"] {
            try hook("SubagentStart", #""agent_id": "\#(agent)""#, at: 10)
            try write([Talk.prompt("Look", at: 10), Talk.answer(agent, at: 20)], to: agentFile(agent))
        }
        try hook("SessionStart", #""source": "resume""#, at: 100)
        #expect(try look(at: 110).agentsFailed == 3)
        try hook("SubagentStart", #""agent_id": "a""#, at: 120)
        let activity = try look(at: 130)
        #expect(activity.agentsRunning == 1)
        #expect(activity.agentsFailed == 2)
        #expect(activity.agentsDone == 0)
    }

    @Test("What goes on in a window goes on when the session is opened in another one, and ends with the window")
    func secondWindow() throws {
        let use = Talk.use("Bash", "t1", #"{"description": "Run all tests"}"#)
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", use, at: 50)])
        for agent in ["a", "b"] {
            try hook("SubagentStart", #""agent_id": "\#(agent)""#, at: 10)
            try write([Talk.prompt("Look", at: 10), Talk.answer(agent, at: 20)], to: agentFile(agent))
            try touch(agentFile(agent), at: 20)
        }
        asked.started[8] = Talk.start + 99
        try hook("SessionStart", #""source": "resume""#, at: 100, in: 8)
        try hook("Stop", #""background_tasks": []"#, at: 101, in: 8)
        let first = try look(at: 110)
        #expect(first.work == .tool("Run all tests", others: 0, since: Talk.start + 50))
        #expect((first.agentsRunning, first.agentsFailed) == (2, 0))
        // The other one waits for the user, and whatever it knows of is at work elsewhere.
        let second = try look(at: 110, in: 8)
        #expect(second.work == .waiting(since: Talk.start + 50))
        #expect((second.agentsRunning, second.agentsFailed) == (2, 0))
        #expect(second.everywhere.sessions == 1 && second.everywhere.agentsRunning == 2)
        asked.started[7] = nil
        let last = try look(at: 120, in: 8)
        #expect((last.agentsRunning, last.agentsFailed) == (0, 2))
    }

    @Test(
        "When a session goes on in another process, as in the background, so do the agents that write something there")
    func movedSession() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5, stop: "end_turn")])
        for agent in ["a", "b"] {
            try hook("SubagentStart", #""agent_id": "\#(agent)""#, at: 10)
            try write([Talk.prompt("Look", at: 10), Talk.answer(agent, at: 20)], to: agentFile(agent))
            try touch(agentFile(agent), at: 20)
        }
        asked.started = [8: Talk.start + 99]
        try hook("SessionStart", #""source": "resume""#, at: 100, in: 8)
        #expect(try look(at: 110, in: 8).agentsFailed == 2)
        try touch(agentFile("a"), at: 105)
        let activity = try look(at: 110, in: 8)
        #expect((activity.agentsRunning, activity.agentsFailed) == (1, 1))
    }

    @Test("A clock that was ahead when the window was opened makes nobody take its work for cut off")
    func clockSetBack() throws {
        asked.started[7] = Talk.start + 6_000_000
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Bash", "t1"), at: 50)])
        try hook("SubagentStart", #""agent_id": "a""#, at: 10)
        try write([Talk.prompt("Look", at: 10), Talk.answer("a", at: 20)], to: agentFile("a"))
        let activity = try look(at: 60)
        #expect(activity.work == .tool("running a command", others: 0, since: Talk.start + 50))
        #expect((activity.agentsRunning, activity.agentsFailed) == (1, 0))
        #expect(activity.cacheCountedSince == nil)
    }

    @Test("Whoever waits for agents is told by when agents were done before")
    func agentTimes() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5, stop: "end_turn")])
        for (index, length) in [100, 200, 300, 400.0].enumerated() {
            try hook("SubagentStart", #""agent_id": "a\#(index)""#, at: 0)
            try hook("SubagentStop", #""agent_id": "a\#(index)""#, at: length)
        }
        try hook("SubagentStart", #""agent_id": "now""#, at: 1000)
        #expect(try look(at: 1050).arrival == .expected(in: 250, .similar(.agent, 3, of: 4), .good))
    }

    @Test("A turn is compared with those before it, of this session and of others")
    func turns() throws {
        try write(requests([100, 200, 300, 400]) + [Talk.prompt("Go", at: 1000)])
        #expect(try look(at: 1050).arrival == .expected(in: 250, .similar(.request, 3, of: 4), .good))
        #expect(desk.requests.entries.count == 4)
        // Another session has nothing of its own to compare with.
        let other = try #require(StatusInput(json: Data(#"{"session_id": "z", "transcript_path": "\#(talk).z"}"#.utf8)))
        try Talk.data([Talk.prompt("Go", at: 1000)]).write(to: URL(filePath: talk + ".z"))
        let activity = desk.activity(of: other, goal: nil, now: Date(timeIntervalSince1970: Talk.start + 1050))
        #expect(activity?.arrival == .expected(in: 250, .similar(.request, 3, of: 4), .good))
        #expect(activity?.everywhere.sessions == 2)
    }

    @Test("A request is remembered once, also when Claude goes on with it after its last word")
    func rememberedRequests() throws {
        let known = { desk.requests.entries.map(\.seconds) }
        try write(requests([100]))
        for second in [110, 120.0] { _ = try look(at: second) }
        #expect(known() == [100])
        // The next one has come before anybody could look at its end.
        try write([
            Talk.prompt("More", at: 200), Talk.answer("m1", at: 230, stop: "end_turn"), Talk.prompt("x", at: 231),
        ])
        _ = try look(at: 232)
        #expect(known() == [100, 30])
        // A Stop hook sends Claude on, and later its agents do.
        try write([Talk.answer("m2", at: 240, stop: "end_turn")])
        _ = try look(at: 241)
        #expect(known() == [100, 30, 9])
        try write([Talk.feedback(at: 255), Talk.answer("m3", at: 310, stop: "end_turn"), Talk.turn(agents: 1, at: 310)])
        _ = try look(at: 400)
        #expect(known() == [100, 30, 9])
        try write([Talk.notification([("a", "completed")], at: 420), Talk.answer("m4", at: 431, stop: "end_turn")])
        try write([Talk.turn(at: 431)])
        _ = try look(at: 500)
        #expect(known() == [100, 30, 200])
        // Claude Code goes on with this one when a limit has reset.
        try write([Talk.prompt("y", at: 600), Talk.answer("m5", at: 610, stop: "end_turn"), Talk.wait(at: 611)])
        _ = try look(at: 700)
        try write([Talk.continuation(at: 2870), Talk.answer("m6", at: 2890, stop: "end_turn")])
        _ = try look(at: 2891)
        #expect(known() == [100, 30, 200, 30])
    }

    @Test("In a session with teammates, Claude Code does not note how long a turn took, and it is known all the same")
    func requestsOfATeam() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", at: 100, stop: "end_turn"),
            Talk.messages([("view", nil)], at: 500), Talk.answer("m2", at: 520, stop: "end_turn"),
            Talk.messages([("view", "One more thing"), ("map", nil)], at: 900), Talk.answer("m3", at: 905),
        ])
        _ = try look(at: 910)
        #expect(desk.requests.entries.map(\.seconds) == [100, 20])
    }

    @Test("A step that is taken up again is not done anymore, whoever does that")
    func reopenedStep() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for id in 1...3 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 100) }
        for (id, second) in [(1, 160.0), (2, 220)] { try hook("TaskCompleted", #""task_id": "\#(id)""#, at: second) }
        let done = {
            guard case .expected(_, .plan(let plan, _), _) = try look(at: $0).arrival else { return Int?.none }
            return plan.done
        }
        #expect(try done(221) == 2)
        let again = { (step: Int) in Talk.use("TaskUpdate", "t", #"{"taskId": "\#(step)", "status": "in_progress"}"#) }
        try write([Talk.answer("m2", again(3) + "," + again(2), at: 230)])
        #expect(try done(231) == 1)
        try hook("TaskCompleted", #""task_id": "2""#, at: 290)
        #expect(try done(291) == 2)
        try hook("SubagentStart", #""agent_id": "a""#, at: 292)
        try write([Talk.answer("a1", again(1), at: 295)], to: agentFile("a"))
        #expect(try done(296) == 1)
    }

    @Test("A step that Claude has taken off its list is not waited for")
    func deletedStep() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for id in 1...3 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 100) }
        try hook("TaskCompleted", #""task_id": "1""#, at: 160)
        let plan = { (total: Int) in
            Plan(
                done: 1, total: total, unit: "steps", began: Talk.start + 100, lastDone: Talk.start + 160, changes: 1)
        }
        #expect(try look(at: 160).arrival == .expected(in: 120, .plan(plan(3), each: 60), .good))
        let deletion = Talk.use("TaskUpdate", "t1", #"{"taskId": "3", "status": "deleted"}"#)
        try write([Talk.answer("m2", deletion, at: 160)])
        #expect(try look(at: 160).arrival == .expected(in: 60, .plan(plan(2), each: 60), .good))
    }

    @Test("Steps that are left of an earlier request say nothing about the one at hand")
    func earlierSteps() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for id in 1...3 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 100) }
        try hook("TaskCompleted", #""task_id": "1""#, at: 160)
        try write([Talk.answer("m2", at: 200, stop: "end_turn"), Talk.prompt("Now this", at: 1000)])
        for id in 4...5 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 1010) }
        try hook("TaskCompleted", #""task_id": "4""#, at: 1060)
        let plan = Plan(
            done: 1, total: 2, unit: "steps", began: Talk.start + 1010, lastDone: Talk.start + 1060, changes: 1)
        #expect(try look(at: 1060).arrival == .expected(in: 50, .plan(plan, each: 50), .good))
    }

    @Test("What Claude has counted says more than earlier turns, and its own task list says it best")
    func plans() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.text("2 of 12 files"), at: 100),
            Talk.answer("m2", Talk.text("4 of 12 files, 1 of 3 tests"), at: 300),
        ])
        let goal = Goal(quote: "2 of 12 files", unit: "files", messages: ["2 of 12 files"])
        let plan = Plan(
            done: 4, total: 12, unit: "files", began: Talk.start + 100, doneBefore: 2, lastDone: Talk.start + 300,
            changes: 1, lastSaid: Talk.start + 300)
        #expect(try look(at: 300, goal: goal).arrival == .expected(in: 800, .plan(plan, each: 100), .good))
        #expect(try look(at: 300).arrival == .expected(in: 900, .guess(.nothing), .warning))

        for id in 1...4 { try hook("TaskCreated", #""task_id": "\#(id)""#, at: 200) }
        #expect(try look(at: 300, goal: goal).arrival == .expected(in: 800, .plan(plan, each: 100), .good))
        try hook("TaskCompleted", #""task_id": "1""#, at: 260)
        let list = Plan(
            done: 1, total: 4, unit: "steps", began: Talk.start + 200, lastDone: Talk.start + 260, changes: 1)
        #expect(try look(at: 260, goal: goal).arrival == .expected(in: 180, .plan(list, each: 60), .good))

        // The next day, the user asks for something else.
        try write([Talk.answer("m3", at: 400, stop: "end_turn"), Talk.turn(at: 401)])
        try write([Talk.prompt("What is 2 + 2?", at: 90_000)])
        #expect(try look(at: 90_010, goal: goal).arrival == .expected(in: 180, .guess(.nothing), .warning))
    }

    @Test("An error of the API counts until there is an answer again")
    func trouble() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        try hook("StopFailure", #""error": "server_error""#, at: 10)
        #expect(try look(at: 11).trouble == Trouble(error: "server_error", time: Talk.start + 10))
        try write([Talk.prompt("Again", at: 20), Talk.answer("m2", at: 25)])
        #expect(try look(at: 26).trouble == nil)
        #expect(try look(at: 26).lastAnswer == Talk.start + 25)
    }

    @Test("What is too long to be read at once is counted in the background, and only once")
    func history() throws {
        let filler = String(repeating: "x", count: 900_000)
        let early = [
            Talk.prompt("Go", at: 0), Talk.compaction(at: 1),
            Talk.answer("m0", Talk.use("Skill", "k", #"{"skill": "a"}"#), at: 2), Talk.launch("c1", at: 3),
            Talk.answer("n0", at: 5, stop: "end_turn"), Talk.prompt("More", at: 6), Talk.launch("c2", at: 6),
            Talk.notification([("c1", "completed")], at: 6),
        ]
        try write(early + (0..<6).map { Talk.result(of: "t\($0)", filler, at: 7) } + [Talk.compaction(at: 8)])
        // Nobody claims a number before all of it is counted.
        #expect(try look(at: 10).totals == nil)
        #expect(try look(at: 20).totals == nil)
        #expect(asked.histories.count == 1)
        let request = try #require(asked.histories.first)
        #expect(request.session == "s")
        #expect(request.file == talk)

        desk.readHistory(of: "s", in: talk, before: request.end)
        let totals = ConversationTotals(compactions: 2, skills: ["a": 1], tools: ["Skill": 1])
        #expect(try look(at: 30).totals == totals)
        #expect(desk.requests.entries.map(\.seconds) == [5])
        #expect(desk.commands.entries.map(\.seconds) == [3])
        // The other one has begun in that part, and goes on.
        try write([Talk.answer("m1", at: 31, stop: "end_turn")])
        try hook("Stop", #""background_tasks": [{"id": "c2", "type": "shell"}]"#, at: 32)
        #expect(try look(at: 126).arrival == .expected(in: 360, .guess(.nothing), .warning))

        // So much has been added that the count begins anew: only what is missing has to be read.
        try write((0..<40).map { Talk.result(of: "u\($0)", filler, at: 40) } + [Talk.compaction(at: 41)])
        #expect(try look(at: 130).totals == nil)
        #expect(try look(at: 140).totals == nil)
        #expect(asked.histories.count == 2)
        desk.readHistory(of: "s", in: talk, before: asked.histories[1].end)
        #expect(try look(at: 710).totals?.compactions == 3)
        // This time the last one there has ended, too.
        #expect(desk.requests.entries.map(\.seconds) == [5, 25])
    }

    @Test("A turn that has begun before what is read has begun when the history says")
    func longTurn() throws {
        let filler = String(repeating: "x", count: 900_000)
        try write([Talk.prompt("Old", at: 0), Talk.turn(at: 5), Talk.prompt("Go", at: 100)])
        try write((0..<6).map { Talk.result(of: "t\($0)", filler, at: 400) })
        var arrival = try look(at: 700).arrival
        #expect(arrival == .expected(in: 900, .guess(.nothing), .warning))
        desk.readHistory(of: "s", in: talk, before: try #require(asked.histories.first?.end))
        arrival = try look(at: 700).arrival
        #expect(arrival == .expected(in: 1800, .guess(.nothing), .warning))
        try write([Talk.turn(at: 800)])
        arrival = try look(at: 801).arrival
        #expect(arrival == .over(.completed, at: Talk.start + 800, took: 700))
        try write([Talk.prompt("More", at: 900)])
        arrival = try look(at: 1000).arrival
        #expect(arrival == .expected(in: 300, .guess(.nothing), .warning))
    }

    @Test("A turn that goes on after a usage limit has begun when the history says, and that time was no work")
    func limitAfterALongTurn() throws {
        let filler = String(repeating: "x", count: 900_000)
        try write([Talk.prompt("Go", at: 100)] + (0..<6).map { Talk.result(of: "t\($0)", filler, at: 400) })
        try write([Talk.refusal(at: 500), Talk.wait(at: 500), Talk.continuation(at: 2870)])
        _ = try look(at: 2900)
        desk.readHistory(of: "s", in: talk, before: try #require(asked.histories.first?.end))
        #expect(try look(at: 3000).arrival == .expected(in: 1590, .guess(.nothing), .warning))
        try write([Talk.answer("m1", at: 3100, stop: "end_turn"), Talk.turn(at: 3100)])
        #expect(try look(at: 3110).arrival == .over(.completed, at: Talk.start + 3100, took: 3000, paused: 2370))
    }

    @Test("How long a request took is not said as long as nobody knows when it has begun")
    func unknownBeginning() throws {
        let filler = String(repeating: "x", count: 900_000)
        try write([Talk.prompt("Go", at: 100)] + (0..<6).map { Talk.result(of: "t\($0)", filler, at: 400) })
        try write([Talk.answer("m1", at: 500, stop: "end_turn"), Talk.turn(at: 501)])
        var arrival = try look(at: 700).arrival
        #expect(arrival == .over(.completed, at: Talk.start + 500, took: nil))
        desk.readHistory(of: "s", in: talk, before: try #require(asked.histories.first?.end))
        arrival = try look(at: 700).arrival
        #expect(arrival == .over(.completed, at: Talk.start + 500, took: 400))
    }

    @Test("What was over before the part that is read is not the request at hand")
    func endedInHistory() throws {
        // It says nothing about the work, and there is much of it.
        let filler = #"{"type":"attachment","text":""# + String(repeating: "x", count: 900_000) + #""}"#
        try write([Talk.prompt("Old", at: 0), Talk.answer("m0", at: 5, stop: "end_turn")])
        try write(Array(repeating: filler, count: 6))
        try write([Talk.result(of: "t", at: 400), Talk.answer("m1", at: 500, stop: "end_turn")])
        for _ in 1...2 {
            #expect(try look(at: 700).arrival == .over(.completed, at: Talk.start + 500, took: nil))
            desk.readHistory(of: "s", in: talk, before: try #require(asked.histories.first?.end))
        }
        #expect(try look(at: 700).totals != nil)
    }

    @Test("Whoever reads a history goes on when more was asked for in the meantime")
    func laterQuestion() throws {
        let filler = String(repeating: "x", count: 900_000)
        try write([Talk.compaction(at: 1)] + (0..<6).map { Talk.result(of: "t\($0)", filler, at: 2) })
        _ = try look(at: 10)
        try write([Talk.compaction(at: 11)] + (0..<40).map { Talk.result(of: "u\($0)", filler, at: 12) })
        #expect(try look(at: 20).totals == nil)
        #expect(asked.histories.count == 2)
        // The one that was started first.
        desk.readHistory(of: "s", in: talk, before: asked.histories[0].end)
        #expect(try look(at: 30).totals?.compactions == 2)
    }

    @Test("Only one at a time reads a history, and what was read of it before is not read again")
    func oneHistory() throws {
        try write([Talk.compaction(at: 1), Talk.compaction(at: 2)])
        let size = UInt64(try Data(contentsOf: URL(filePath: talk)).count)
        let folder = desk.cache.folder(for: "history\ns")
        _ = try FolderLock.holding(folder, attempts: 1) { desk.readHistory(of: "s", in: talk, before: size) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: desk.cache.folder.path).count == 1)
        desk.readHistory(of: "s", in: talk, before: size)
        #expect(try FileManager.default.contentsOfDirectory(atPath: desk.cache.folder.path).count == 2)
    }

    @Test("A history that does not come is asked for again after a while, and one that cannot be read is none")
    func missingHistory() throws {
        try write((0..<6).map { Talk.result(of: "t\($0)", String(repeating: "x", count: 900_000), at: 4) })
        for second in [0, 60, 599, 601.0] { _ = try look(at: second) }
        #expect(asked.histories.count == 2)
        desk.readHistory(of: "s", in: "/nowhere", before: 900)
        #expect(try look(at: 602).totals == nil)
    }

    @Test("What was kept and cannot be true is counted anew")
    func damagedFiles() throws {
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Bash", "t1"), at: 5)])
        #expect(try look(at: 6).totals?.tools == ["Bash": 1])
        let sessions = desk.cache.folder
        for name in try FileManager.default.contentsOfDirectory(atPath: sessions.path) {
            let file = sessions.appending(path: name)
            let text = try String(contentsOf: file, encoding: .utf8)
            try text.replacing(#""Bash":1"#, with: #""Bash":9223372036854775807"#).write(
                to: file, atomically: true, encoding: .utf8)
        }
        try write([Talk.answer("m2", Talk.use("Bash", "t2"), at: 7)])
        #expect(try look(at: 8).totals?.tools == ["Bash": 2])
    }

    @Test("A compaction that only the hook has heard of counts, too")
    func hookIsFaster() throws {
        try write([Talk.compaction(at: 1)])
        #expect(try look(at: 2).totals?.compactions == 1)
        try hook("PostCompact", at: 3)
        try hook("PostCompact", at: 4)
        #expect(try look(at: 5).totals?.compactions == 2)
    }

    /// What the numbers cover, and since when the use of the cache counts, in seconds after the start.
    private func counted(at second: Double, lasting duration: Double) throws -> (CountPeriod, Double?) {
        let activity = try look(at: second, fields: #", "cost": {"total_duration_ms": \#(duration * 1000)}"#)
        return (activity.counted, activity.cacheCountedSince.map { $0 - Talk.start })
    }

    /// What came after so many seconds.
    private func since(_ second: Double) -> CountPeriod { .since(Talk.start + second) }

    @Test("It says since when the numbers of Claude Code count when that is not since the session has begun")
    func counts() throws {
        #expect(try counted(at: 0, lasting: 5) == (.session, nil))
        try write([Talk.prompt("Go", at: 7)])
        #expect(try counted(at: 1000, lasting: 1005) == (.session, nil))
        #expect(try look(at: 1001).began == Talk.start + 7)
        // Somebody has used /login 1500 seconds after the start.
        #expect(try counted(at: 1510, lasting: 10) == (since(1500), nil))
        // The session was closed after that, and taken up again much later. The cache is counted by the new process.
        try hook("SessionStart", #""source": "resume""#, at: 90_000)
        #expect(try counted(at: 90_010, lasting: 30) == (since(1500), 90_000))
    }

    @Test("What a new session of an old conversation counts is known from the hook of its process")
    func firstLookAfterResuming() throws {
        try write([Talk.prompt("Go", at: 7)])
        try hook("SessionStart", #""source": "resume""#, at: 90_000)
        #expect(try counted(at: 90_010, lasting: 3000) == (.session, 90_000))
        #expect(try counted(at: 90_020, lasting: 3010) == (.session, 90_000))
    }

    @Test("A login from before the first look is known, also when nobody has said anything since")
    func earlierLogin() throws {
        try write([Talk.prompt("Go", at: 7)])
        #expect(try counted(at: 90_010, lasting: 3000) == (.session, nil))
        #expect(try counted(at: 90_020, lasting: 3010) == (since(87_010), nil))
    }

    @Test("A program that is younger than its conversation has taken that up again, also when no hook has told of it")
    func installedAfterResuming() throws {
        try write([Talk.prompt("Go", at: 7)])
        asked.started[7] = Talk.start + 90_000
        #expect(try counted(at: 90_010, lasting: 3000) == (.session, 90_000))
        #expect(try counted(at: 90_020, lasting: 3010) == (.session, 90_000))
        // Then somebody has used /login.
        #expect(try counted(at: 91_000, lasting: 10) == (since(90_990), 90_000))
    }

    @Test("What another window with the same session does changes nothing about this one")
    func otherWindow() throws {
        try write([Talk.prompt("Go", at: 7)])
        #expect(try counted(at: 1000, lasting: 1005) == (.session, nil))
        try hook("SessionStart", #""source": "resume""#, at: 1500, in: 8)
        #expect(try counted(at: 1510, lasting: 1515) == (.session, nil))
        let activity = try look(at: 1510, fields: #", "cost": {"total_duration_ms": 10000}"#, in: 8)
        #expect(activity.counted.start == Talk.start + 1500)
        #expect(activity.cacheCountedSince == Talk.start + 1500)
        #expect(try counted(at: 1520, lasting: 1525) == (.session, nil))
    }

    @Test("With /clear everything begins anew, in whatever order the hook and the first line come")
    func clear() throws {
        try write([Talk.prompt("Go", at: 7)])
        try hook("SessionStart", #""source": "clear""#, at: 7.02)
        #expect(try counted(at: 100, lasting: 95) == (.session, nil))
    }

    @Test("A step that was put back stays open when the file of the teammate who has done it is read once more")
    func stepPutBack() throws {
        let set = { (status: String, id: String, second: Double) in
            Talk.answer(id, Talk.use("TaskUpdate", id, #"{"taskId": "1", "status": "\#(status)"}"#), at: second)
        }
        try write([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 5)])
        for step in 1...3 { try hook("TaskCreated", #""task_id": "\#(step)""#, at: 30) }
        try hook("SubagentStart", #""agent_id": "t""#, at: 40)
        try write([set("in_progress", "a1", 50)], to: agentFile("t"))
        for (step, second) in [(1, 100.0), (2, 160)] {
            try hook("TaskCompleted", #""task_id": "\#(step)""#, at: second)
        }
        let done = {
            guard case .expected(_, .plan(let plan, _), _) = try look(at: $0).arrival else { return Int?.none }
            return plan.done
        }
        #expect(try done(165) == 2)
        try hook("SubagentStop", #""agent_id": "t""#, at: 170)
        for second in [180, 190.0] { _ = try look(at: second) }
        try write([set("pending", "m2", 200)])
        #expect(try done(205) == 1)
        // The teammate is sent on, and its file is read from the beginning.
        try hook("SubagentStart", #""agent_id": "t""#, at: 210)
        #expect(try done(215) == 1)
    }

    @Test("Where Claude Code keeps no file of a conversation, only the hooks can tell")
    func withoutFile() throws {
        try hook("SubagentStart", #""agent_id": "a""#, at: 0)
        let activity = try look(at: 9, fields: #", "prompt_cache": {}"#)
        #expect(activity.agentsRunning == 1)
        #expect(activity.longestAgent == 9)
        #expect(activity.work == nil)
        #expect(!activity.isSaved)
        #expect(activity.tokensPerMinute == nil)
        #expect(activity.everywhere.working == 1)
    }

    @Test("An agent whose ID leads somewhere else is not read")
    func strangeAgent() {
        #expect(ConversationFiles(main: "/a/s.jsonl").file(ofAgent: "../../x") == nil)
        #expect(ConversationFiles(main: "/a/s.jsonl").file(ofAgent: "x1") == "/a/s/subagents/agent-x1.jsonl")
        #expect(ConversationFiles(main: "/nowhere/s.jsonl").agents.isEmpty)
    }

    @Test("The cost of an hour is measured from one look to the next")
    func dollarsPerHour() throws {
        #expect(try look(at: 0, fields: #", "cost": {"total_cost_usd": 1}"#).dollarsPerHour == nil)
        let later = try look(at: 360, fields: #", "cost": {"total_cost_usd": 3}"#)
        #expect(abs((later.dollarsPerHour ?? 0) - 20) < 0.001)
        #expect(later.everywhere.dollarsPerHour == later.dollarsPerHour)
    }

    // MARK: While the Mac was asleep

    @Test("A night with the lid closed is no work for anybody: not for a request, a command or an agent")
    func night() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.launch("c", at: 2),
            Talk.answer("m1", Talk.use("Bash", "t1", #"{"description": "Run the tests"}"#), at: 5),
        ])
        try hook("SubagentStart", #""agent_id": "a1""#, at: 4)
        #expect(try look(at: 10).work == .tool("Run the tests", others: 0, since: Talk.start + 5))
        asked.asleep += 32_000
        let morning = try look(at: 32_100)
        #expect(morning.work == .tool("Run the tests", others: 0, since: Talk.start + 32_005))
        #expect(morning.longestAgent == 96)
        #expect(morning.arrival == .expected(in: 3 * 100, .guess(.nothing), .warning))

        try hook("SubagentStop", #""agent_id": "a1""#, at: 32_101)
        try write([
            Talk.notification([("c", "completed")], at: 32_102), Talk.result(of: "t1", at: 32_105),
            Talk.answer("m2", at: 32_110, stop: "end_turn"),
        ])
        let end = Arrival.over(.completed, at: Talk.start + 32_110, took: 32_110, paused: 32_000)
        #expect(try look(at: 32_120).arrival == end)
        #expect(desk.requests.entries.map(\.seconds) == [110])
        #expect(desk.commands.entries.map(\.seconds) == [100])
    }

    @Test("A turn that waits for its agents sleeps as they do, and they are at work as before in the morning")
    func nightWithAgents() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.answer("m1", at: 60, stop: "end_turn"), Talk.turn(agents: 1, at: 61),
        ])
        try hook("SubagentStart", #""agent_id": "a""#, at: 30)
        try hook("Stop", #""background_tasks": [{"id": "a", "type": "subagent"}]"#, at: 61)
        try write([Talk.answer("x1", at: 65)], to: agentFile("a"))
        try touch(agentFile("a"), at: 65)
        _ = try look(at: 70)
        asked.asleep += 32_000
        let morning = try look(at: 32_100)
        #expect((morning.agentsRunning, morning.agentsFailed, morning.longestAgent) == (1, 0, 70))
        #expect(morning.work == .agents(since: Talk.start + 32_060))

        try hook("SubagentStop", #""agent_id": "a", "background_tasks": []"#, at: 32_130)
        #expect(desk.record.state(of: "s").agentTimes == [100])
        try write([
            Talk.notification([("a", "completed")], at: 32_130), Talk.answer("m2", at: 32_160, stop: "end_turn"),
            Talk.turn(at: 32_161),
        ])
        let end = Arrival.over(.completed, at: Talk.start + 32_160, took: 32_160, paused: 32_000)
        #expect(try look(at: 32_170).arrival == end)
        #expect(desk.requests.entries.map(\.seconds) == [160])
    }

    @Test("What was done before the Mac fell asleep, or while it was awake for a moment, took no longer than that")
    func beforeTheNight() throws {
        try write([Talk.prompt("Go", at: 0)])
        _ = try look(at: 10)
        try write([Talk.answer("m1", at: 12, stop: "end_turn")])
        asked.asleep += 30_000
        #expect(try look(at: 30_030).arrival == .over(.completed, at: Talk.start + 12, took: 12))

        try write([Talk.prompt("And that", at: 30_040)])
        _ = try look(at: 30_050)
        // It was awake after five hours, and asleep for three more.
        try write([Talk.answer("m2", at: 48_060, stop: "end_turn")])
        asked.asleep += 28_000
        let end = Arrival.over(.completed, at: Talk.start + 48_060, took: 18_020, paused: 18_010)
        #expect(try look(at: 58_100).arrival == end)
        #expect(desk.requests.entries.map(\.seconds) == [12, 10])
    }

    @Test("A command in the background is not taken for a server only because the Mac was asleep")
    func commandAfterTheNight() throws {
        try write([
            Talk.prompt("Go", at: 0), Talk.launch("x", at: 30), Talk.answer("m1", at: 30, stop: "end_turn"),
            Talk.turn(at: 31),
        ])
        try hook("Stop", #""background_tasks": [{"id": "x", "type": "shell", "description": "Test the app"}]"#, at: 32)
        _ = try look(at: 40)
        asked.asleep += 30_000
        #expect(try look(at: 30_100).work == .background("Test the app", others: 0, since: Talk.start + 30_030))
    }

    @Test("The Mac was asleep where nothing has happened for longest, and not while a command was at work before that")
    func longestSilence() throws {
        try write([Talk.prompt("Go", at: 0), Talk.launch("c", at: 10)])
        _ = try look(at: 10)
        try write([Talk.notification([("c", "completed")], at: 100), Talk.answer("m1", at: 110, stop: "end_turn")])
        asked.asleep += 32_000
        _ = try look(at: 32_200)
        #expect(desk.commands.entries.map(\.seconds) == [90])
    }

    @Test("An answer that was on its way when the Mac fell asleep took no longer than the Mac was awake")
    func answerAfterTheNight() throws {
        try write([Talk.prompt("Go", at: 0)])
        _ = try look(at: 10)
        asked.asleep += 32_000
        _ = try look(at: 32_010)
        try write([Talk.answer("m1", at: 32_024, stop: "end_turn")])
        #expect(try look(at: 32_030).latency == 24)
    }

    @Test("After a new start of the Mac its sleep is counted from the beginning")
    func newStart() throws {
        try write([Talk.prompt("Go", at: 0)])
        _ = try look(at: 10)
        asked.asleep = 3
        _ = try look(at: 20)
        asked.asleep += 4000
        #expect(try look(at: 4100).arrival == .expected(in: 3 * 100, .guess(.nothing), .warning))
    }

    @Test("A moment of sleep does not matter, nor does a new start of the Mac, and a question waits all the same")
    func shortSleep() throws {
        try write([Talk.prompt("Go", at: 0)])
        _ = try look(at: 10)
        asked.asleep += 59
        #expect(try look(at: 80).arrival == .expected(in: 3 * 80, .guess(.nothing), .warning))
        asked.asleep = 3
        #expect(try look(at: 100).arrival == .expected(in: 3 * 100, .guess(.nothing), .warning))
        try write([Talk.answer("m1", Talk.use("AskUserQuestion", "q"), at: 110)])
        _ = try look(at: 120)
        asked.asleep += 5000
        #expect(try look(at: 5200).work == .question(since: Talk.start + 110))
        try write([Talk.result(of: "q", at: 5210), Talk.answer("m2", at: 5230, stop: "end_turn")])
        _ = try look(at: 5240)
        #expect(desk.requests.entries.map(\.seconds) == [130])
    }
}
