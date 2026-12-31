import Foundation
import Testing

@testable import StatusLineKit

struct SessionRecordTests {
    private func event(_ name: String, _ fields: String = "") throws -> HookEvent {
        let json = #"{"session_id": "s", "hook_event_name": "\#(name)"\#(fields.isEmpty ? "" : ", " + fields)}"#
        return try #require(HookEvent(json: Data(json.utf8)))
    }

    private func start(_ agent: String) throws -> HookEvent { try event("SubagentStart", #""agent_id": "\#(agent)""#) }

    /// The end of an agent, with everybody who is in the list by then.
    private func stop(_ agent: String, _ list: [String]? = nil, type: String = "general-purpose") throws -> HookEvent {
        try event(
            "SubagentStop",
            #""agent_id": "\#(agent)", "agent_type": "\#(type)""# + (list.map { ", " + tasks($0) } ?? ""))
    }

    private func tasks(_ agents: [String], _ others: [String] = [], teammates: Int = 0) -> String {
        let list =
            agents.map { #"{"id": "\#($0)", "type": "subagent"}"# }
            + others.map { #"{"type": "shell", "description": "\#($0)"}"# }
            + (0..<teammates).map { #"{"id": "t\#($0)", "type": "teammate", "description": "Review"}"# }
        return #""background_tasks": [\#(list.joined(separator: ", "))]"#
    }

    private func state(_ events: [(event: HookEvent, time: Double)]) -> SessionRecord.State {
        events.reduce(into: SessionRecord.State()) { $0.take($1.event, at: $1.time) }
    }

    // MARK: Agents

    @Test("An agent is at work from its start to its end, and its time is remembered")
    func agents() throws {
        var state = state([(try start("a"), 10), (try start("b"), 20)])
        #expect(state.atWork.mapValues(\.began) == ["a": 10, "b": 20])
        // The one that ends is still in the list.
        state.take(try stop("a", ["a", "b"]), at: 70)
        #expect(state.atWork.keys.sorted() == ["b"])
        #expect(state.agentTimes == [60])
        #expect(state.stopped.isEmpty)
    }

    @Test("The time that the Mac was asleep is not remembered, and after a new start of it that is counted anew")
    func sleep() throws {
        for (asleep, seconds) in [(500.0, 60.0), (520, 40), (3, 60)] {
            var state = SessionRecord.State()
            state.take(try start("a"), at: 10, asleep: 500)
            state.take(try stop("a"), at: 70, asleep: asleep)
            #expect(state.agentTimes == [seconds])
        }
    }

    @Test("Claude Code's own helpers end without ever having started, and are nobody's agents")
    func helpers() throws {
        #expect(state([(try stop("helper", [], type: ""), 5)]) == SessionRecord.State())
        #expect(state([(try stop("helper", ["helper"], type: ""), 5)]) == SessionRecord.State())
    }

    @Test("No hook hears of an agent that is stopped, but it is missing at the end of the turn")
    func stoppedAgents() throws {
        var state = state([(try start("a"), 1), (try start("b"), 1), (try start("c"), 1)])
        // This one may only have started too late for the list.
        state.take(try stop("a", ["a", "b"]), at: 5)
        #expect(state.atWork.keys.sorted() == ["b", "c"])
        // Now it was in a list before.
        state.take(try start("d"), at: 6)
        state.take(try stop("d", ["c", "d"]), at: 7)
        #expect(state.atWork.keys.sorted() == ["c"])
        #expect(state.stopped == ["b"])
        state.take(try event("Stop", tasks([])), at: 8)
        #expect(state.atWork.isEmpty)
        #expect(state.stopped == ["b", "c"])
        // Somebody has sent it another message.
        state.take(try start("c"), at: 9)
        #expect(state.stopped == ["b"])
        #expect(state.atWork["c"]?.began == 9)
    }

    @Test("A teammate is at work from its start to its end, and that it is not in a list says nothing")
    func teammates() throws {
        var state = state([(try start("aview-1"), 1), (try start("a2"), 1)])
        // The list has it under another name, and does not say whether it is at work.
        state.take(try event("Stop", tasks(["a2"], teammates: 1)), at: 5)
        #expect(state.atWork.keys.sorted() == ["a2", "aview-1"])
        state.take(try stop("aview-1", ["a2"], type: "view"), at: 21)
        #expect(state.agentTimes == [20])
        #expect(state.window(of: 0).background.isEmpty)
        // It gets something else to do.
        state.take(try start("aview-1"), at: 30)
        // The other one was in a list before, so it has been stopped.
        state.take(try event("Stop", tasks([], teammates: 1)), at: 40)
        #expect(state.atWork.keys.sorted() == ["aview-1"])
        #expect(state.stopped == ["a2"])
        // Once there are none anymore, it cannot be one.
        state.take(try event("Stop", tasks([])), at: 50)
        #expect(state.atWork.isEmpty)
        #expect(state.stopped == ["a2", "aview-1"])
    }

    @Test("Agents that were at work before anybody listened are known from the list, but not since when")
    func earlierAgents() throws {
        var state = state([(try event("Stop", tasks(["old"])), 5)])
        #expect(state.atWork["old"] == .init(began: nil, listedAt: 5, process: 0))
        state.take(try stop("old"), at: 9)
        #expect(state.atWork.isEmpty)
        #expect(state.agentTimes.isEmpty)
    }

    @Test("A version that says nothing about the background changes nothing")
    func noList() throws {
        let state = state([(try start("a"), 1), (try event("Stop"), 2)])
        #expect(state.atWork.count == 1)
        #expect(state.window(of: 0).background.isEmpty)
    }

    @Test("Hooks that get to work in another order tell the same story in the end")
    func disorder() throws {
        let ids = (0..<5).map { "a\($0)" }
        let starts = try ids.enumerated().map { (event: try start($1), time: Double($0)) }
        // They end one after the other, and each list has those that are left, the one that ends included.
        let ends = try ids.enumerated().map { (event: try stop($1, Array(ids[$0...])), time: 100 + Double($0)) }
        let last = (event: try event("Stop", tasks([])), time: 200.0)
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            let state = state((starts + ends + [last]).shuffled(using: &generator))
            #expect(state.atWork.isEmpty)
            #expect(state.stopped.isEmpty)
        }
    }

    @Test("An end that is heard of before the start is the end all the same")
    func endBeforeStart() throws {
        let state = state([(try stop("a"), 70), (try start("a"), 10)])
        #expect(state.atWork.isEmpty)
        #expect(state.agentTimes == [60])
    }

    @Test("An old list neither brings back who has ended nor stops who has started since")
    func oldList() throws {
        var state = state([(try start("a"), 1), (try stop("a"), 50), (try start("b"), 60)])
        state.take(try event("Stop", tasks(["a"])), at: 49)
        #expect(state.atWork.keys.sorted() == ["b"])
        #expect(state.stopped.isEmpty)
        // An end from before it was started once more.
        state.take(try stop("b"), at: 55)
        #expect(state.atWork.keys.sorted() == ["b"])
    }

    @Test("An agent that was started once more goes on, whichever hook gets to work first")
    func restart() throws {
        let events = [(event: try start("a"), time: 1.0), (try stop("a"), 50), (try start("a"), 51)]
        for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
            let state = state(order.map { events[$0] })
            #expect(state.atWork["a"]?.began == 51)
        }
    }

    @Test("After ten minutes nobody remembers an end: whoever is in a list by then is at work again")
    func forgottenEnd() throws {
        var state = state([(try stop("a"), 5), (try event("Stop", tasks(["a"])), 600)])
        #expect(state.atWork.isEmpty)
        state.take(try event("Stop", tasks(["a"])), at: 610)
        #expect(state.atWork["a"]?.listedAt == 610)
    }

    @Test("Agents that were cut off with the program have failed, until they are started again")
    func cutOff() throws {
        var state = state([(try start("a"), 1), (try start("b"), 2)])
        state.take(try event("SessionStart", #""source": "resume""#), at: 9)
        #expect(state.atWork.isEmpty)
        #expect(state.stopped == ["a", "b"])
        state.take(try start("a"), at: 10)
        #expect(state.stopped == ["b"])
    }

    // MARK: Everything else

    @Test("What else runs in the background is known until the next turn ends")
    func background() throws {
        var state = state([(try event("Stop", tasks(["a"], ["Build the app", "Watch the log"])), 2)])
        #expect(state.window(of: 0).background.map(\.label) == ["Build the app", "Watch the log"])
        #expect(state.window(of: 0).schedules.isEmpty)
        state.take(try event("Stop", tasks([]) + #", "session_crons": [{"schedule": "5 4 * * *"}]"#), at: 3)
        #expect(state.window(of: 0).background.isEmpty)
        #expect(state.window(of: 0).schedules == [Schedule(expression: "5 4 * * *", isRecurring: false)])
        state.take(try event("Stop", tasks([], ["Older"])), at: 1)
        #expect(state.window(of: 0).background.isEmpty)
        #expect(state.window(of: 0).turnEnded == 3)
    }

    @Test("When the program starts anew, nothing goes on in it but the schedules of a session that is taken up again")
    func sessionStart() throws {
        for (source, isOver) in [("startup", true), ("resume", true), ("clear", true), ("compact", false)] {
            let state = state([
                (try event("Stop", tasks(["a"], ["Build"]) + #", "session_crons": [{"schedule": "5 4 * * *"}]"#), 1),
                (try event("SessionStart", #""source": "\#(source)""#), 2),
            ])
            #expect(state.atWork.isEmpty == isOver)
            #expect(state.window(of: 0).background.isEmpty == isOver)
            #expect(state.window(of: 0).schedules.isEmpty == ["startup", "clear"].contains(source))
            #expect((state.window(of: 0).resumedAt == 2) == ["resume", "clear"].contains(source))
        }
    }

    @Test("A start that is heard of too late takes nothing away from the turn that has ended after it")
    func lateStart() throws {
        let state = state([
            (try event("Stop", tasks(["a"], ["Build"]) + #", "session_crons": [{"schedule": "5 4 * * *"}]"#), 9),
            (try event("SessionStart", #""source": "clear""#), 2),
        ])
        #expect(state.window(of: 0).background.map(\.label) == ["Build"])
        #expect(state.window(of: 0).schedules.count == 1)
        #expect(state.atWork.keys.sorted() == ["a"])
        #expect(state.window(of: 0).resumedAt == 2)
    }

    @Test("When the clock was set back, what is heard then counts all the same")
    func clockSetBack() throws {
        var state = state([(try event("Stop", tasks([], ["Older"])), 9000)])
        // No hook is so late.
        state.take(try event("Stop", tasks([], ["Build"])), at: 8399)
        #expect(state.window(of: 0).background.map(\.label) == ["Build"])
        #expect(state.window(of: 0).turnEnded == 8399)
        state.take(try event("Stop", tasks([], ["Older"])), at: 7799)
        #expect(state.window(of: 0).background.map(\.label) == ["Build"])
        state.take(try event("StopFailure"), at: 1000)
        #expect(state.window(of: 0).trouble?.time == 1000)
    }

    @Test("Only the context of the session itself counts as compacted")
    func compactions() throws {
        let inAgent = try event("PostCompact", #""agent_id": "a""#)
        #expect(state([(try event("PostCompact"), 1), (inAgent, 2), (try event("PostCompact"), 3)]).compactions == 2)
    }

    @Test("Trouble is over when a turn ends well after it")
    func trouble() throws {
        var state = state([(try event("StopFailure", #""error": "server_error""#), 5)])
        #expect(state.window(of: 0).trouble == Trouble(error: "server_error", time: 5))
        state.take(try event("Stop"), at: 4)
        #expect(state.window(of: 0).trouble != nil)
        state.take(try event("Stop"), at: 9)
        #expect(state.window(of: 0).trouble == nil)
        state.take(try event("StopFailure"), at: 8)
        #expect(state.window(of: 0).trouble == nil)
        state.take(try event("StopFailure", #""agent_id": "a""#), at: 10)
        #expect(state.window(of: 0).trouble == nil)
        state.take(try event("StopFailure"), at: 10)
        #expect(state.window(of: 0).trouble == Trouble(error: "", time: 10))
    }

    @Test("The steps on the task list are heard of from the session and from its teammates")
    func steps() throws {
        var state = SessionRecord.State()
        #expect(state.steps == nil)
        for id in ["1", "2"] { state.take(try event("TaskCreated", #""task_id": "\#(id)""#), at: 10) }
        state.take(try event("Stop"), at: 20)
        let mate = #""agent_id": "amate-1", "agent_type": "mate", "teammate_name": "mate""#
        state.take(try event("TaskCreated", #""task_id": "3", \#(mate)"#), at: 30)
        state.take(try event("TaskCompleted", #""task_id": "1", \#(mate)"#), at: 70)
        #expect(
            state.steps?.plan(since: 5, now: 80)
                == Plan(done: 1, total: 3, unit: "steps", began: 10, lastDone: 70, changes: 1))
    }

    // MARK: On disk

    @Test("Hooks that run at the same moment lose nothing")
    func concurrency() async throws {
        let folder = try TemporaryFolder()
        let cache = Cache(folder: folder.url)
        let record = SessionRecord(cache: cache)
        let events = try (0..<40).map { try start("a\($0)") }
        await withTaskGroup { group in
            for event in events { group.addTask { SessionRecord(cache: cache).record(event, at: .now, in: 7) } }
        }
        #expect(record.state(of: "s").atWork.count == 40)
        #expect(record.state(of: "another") == SessionRecord.State())
    }

    @Test("Of a session in which nothing has happened that anybody would miss, nothing is kept")
    func nothingToKeep() throws {
        let folder = try TemporaryFolder()
        let record = SessionRecord(cache: Cache(folder: folder.url.appending(path: "sessions")))
        let files = { try? FileManager.default.contentsOfDirectory(atPath: record.cache.folder.path) }
        for event in [
            try event("SessionStart", #""source": "startup""#), try event("Stop", tasks([])), try event("Stop"),
        ] {
            record.record(event, at: .now, in: 7)
        }
        #expect(files() == nil)
        record.record(try event("PostCompact"), at: .now, in: 7)
        #expect(files()?.count == 1)
        record.record(try event("Stop", tasks([])), at: .now, in: 7)
        #expect(record.state(of: "s").window(of: 7).turnEnded > 0)
    }

    @Test("Where nothing can be written, nothing is known")
    func unwritable() throws {
        let record = SessionRecord(cache: Cache(folder: URL(filePath: "/dev/null/x")))
        record.record(try event("PostCompact"), at: .now, in: 7)
        #expect(record.state(of: "s") == SessionRecord.State())
    }

    @Test("A compaction is passed on to whoever looks for ideas, and everything is recorded at its time")
    func receiver() throws {
        let folder = try TemporaryFolder()
        var passedOn = 0
        let receiver = HookReceiver(
            record: SessionRecord(cache: Cache(folder: folder.url)), compacted: { _ in passedOn += 1 })
        for name in ["PostCompact", "Stop", "StopFailure"] {
            receiver.receive(
                Data(#"{"session_id": "s", "hook_event_name": "\#(name)"}"#.utf8),
                at: Date(timeIntervalSince1970: name == "Stop" ? 5 : 9), from: 7)
        }
        receiver.receive(Data("nonsense".utf8))
        #expect(passedOn == 1)
        #expect(receiver.record.state(of: "s").compactions == 1)
        #expect(receiver.record.state(of: "s").window(of: 7).trouble?.time == 9)
        // The time of an event is when Claude Code has started the program for it.
        receiver.receive(Data(#"{"session_id": "t", "hook_event_name": "StopFailure"}"#.utf8))
        let start = try #require(RunningProgram.this).start
        #expect(
            receiver.record.state(of: "t").window(of: RunningProgram.claudeCode).trouble?.time
                == start.timeIntervalSince1970)
    }

    // MARK: Two windows

    /// What two windows do with the same session, each in a process of its own. Both were started at these seconds.
    private func windows(
        _ events: [(event: HookEvent, time: Double, process: Int32)], running: [Int32: Double] = [7: 0, 8: 50]
    ) -> SessionRecord.State {
        events.reduce(into: SessionRecord.State()) {
            $0.take($1.event, at: $1.time, in: $1.process, start: { running[$0] })
        }
    }

    @Test("Each window knows when it has taken the session up, and one that nobody has heard of does not")
    func resumption() throws {
        let resume = try event("SessionStart", #""source": "resume""#)
        let state = windows([(try event("Stop", tasks([], ["Build"])), 3, 7), (resume, 5, 7), (resume, 9, 8)])
        #expect([7, 8, 9].map { state.window(of: $0).resumedAt } == [5, 9, nil])
        // It goes on from what the last one knew.
        #expect(state.window(of: 9).turnEnded == 3)
    }

    @Test("What goes on in one window goes on when the session is opened in another one, and when a turn ends there")
    func secondWindow() throws {
        let cron = #", "session_crons": [{"schedule": "5 4 * * *"}]"#
        var events = [
            (event: try start("a"), time: 10.0, process: Int32(7)),
            (try event("Stop", tasks(["a", "listed"], ["Build"]) + cron), 20, 7),
            (try event("SessionStart", #""source": "resume""#), 50, 8),
            (try event("StopFailure"), 55, 8),
            (try event("Stop", tasks([], ["Watch"])), 60, 8),
        ]
        for count in 2...5 {
            let first = windows(Array(events[..<count]))
            #expect(first.atWork.keys.sorted() == ["a", "listed"] && first.stopped.isEmpty)
            let window = first.window(of: 7)
            #expect(window.turnEnded == 20 && window.background.map(\.label) == ["Build"] && window.trouble == nil)
            #expect(window.schedules.count == 1)
        }
        let both = windows(events)
        #expect(both.window(of: 8).turnEnded == 60)
        #expect(both.window(of: 8).background.map(\.label) == ["Watch"])
        // Whoever is missing in a list of its own window has been stopped.
        events.append((try event("Stop", tasks(["a"])), 70, 7))
        #expect(windows(events).stopped == ["listed"])
    }

    @Test("The next list says which agents have ended with their window, and which were taken over from there")
    func closedWindow() throws {
        let events = [
            (event: try start("a"), time: 10.0, process: Int32(7)), (try start("b"), 60, 8), (try start("c"), 60, 8),
            (try event("SessionStart", #""source": "resume""#), 99, 9), (try event("Stop", tasks(["b"])), 200, 9),
        ]
        #expect(windows(Array(events.dropLast()), running: [9: 90]).atWork.count == 3)
        for (running, stopped) in [
            ([8: 50, 9: 90], ["a"]), ([9: 90], ["a", "c"]), ([7: 0, 8: 50, 9: 90], []),
            // Another program has the ID by now.
            ([7: 80, 8: 50, 9: 90], ["a"]),
            // Both were started before the clock was set back.
            ([7: 5000, 8: 5000, 9: 90], []),
        ] as [([Int32: Double], Set<String>)] {
            let state = windows(events, running: running)
            #expect(state.stopped == stopped)
            #expect(state.atWork["b"]?.process == 9)
        }
    }

    @Test("It keeps the last ten windows, and goes on from a file that says nothing about windows and processes")
    func size() throws {
        let events = try (1...12).map { (event: try event("Stop"), time: Double($0), process: Int32($0)) }
        let state = windows(events, running: [:])
        #expect((state.window(of: 2).turnEnded, state.window(of: 3).turnEnded) == (12, 3))
        let file =
            #"{"atWork": {"a": {"began": 5}}, "ended": {}, "stopped": ["b"], "agentTimes": [9], "compactions": 2}"#
        var read = try JSONDecoder().decode(SessionRecord.State.self, from: Data(file.utf8))
        #expect(read.atWork["a"]?.isCutOff(at: 9, { _ in nil }) == false)
        #expect(read.stopped == ["b"] && read.compactions == 2)
        read.take(try event("Stop", tasks([])), at: 9, in: 7)
        #expect(read.stopped == ["a", "b"])
    }
}
