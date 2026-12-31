import Foundation
import Testing

@testable import StatusLineKit

/// What goes on in a session, and when it is done, for everything that can be known about it.
struct SituationTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    /// Three tenths of these took longer than 100 seconds, and nobody has ever waited for more than 400.
    private static let past = [10, 20, 30, 40, 50, 60, 70, 200, 300, 400.0]

    private static let done = [
        Talk.prompt("Go", at: 0), Talk.launch("a", at: 490), Talk.answer("m1", at: 500, stop: "end_turn"),
    ]

    private func event(_ name: String, _ fields: String) throws -> HookEvent {
        try #require(HookEvent(json: Data(#"{"session_id": "s", "hook_event_name": "\#(name)", \#(fields)}"#.utf8)))
    }

    /// The end of the turn that the lines tell of, a second later.
    private func stop(_ tasks: [String] = [], _ schedules: [String] = []) throws -> SessionRecord.State {
        var state = SessionRecord.State()
        let list = { (items: [String]) in "[\(items.joined(separator: ", "))]" }
        let fields = #""background_tasks": \#(list(tasks)), "session_crons": \#(list(schedules))"#
        state.take(try event("Stop", fields), at: Talk.start + 501)
        return state
    }

    private func command(_ id: String) -> String { #"{"id": "\#(id)", "type": "shell", "description": "Run \#(id)"}"# }
    private let monitor = #"{"id": "m", "type": "monitor", "description": "the log"}"#
    /// It is 22:13:20 in Greenwich when a conversation starts.
    private let everyTenMinutes = #"{"id": "c", "schedule": "*/10 * * * *", "recurring": true}"#
    private func start(at second: Double) throws -> (HookEvent, Double) {
        (try event("SessionStart", #""source": "resume""#), Talk.start + second)
    }

    private func situation(
        _ lines: [String] = done, _ record: SessionRecord.State = .init(), at second: Double,
        _ change: (inout Situation) -> Void = { _ in }
    ) throws -> Situation {
        let file = folder.url.appending(path: "\(UUID().uuidString).jsonl")
        try Talk.data(lines).write(to: file)
        var tally = ConversationTally(of: file.path)
        _ = tally.read(in: Scenario.calendar)
        var situation = Situation(
            tally: tally, record: record.window(of: 0), request: tally.request,
            commandsBegan: tally.commands.began,
            calendar: Scenario.calendar,
            now: Talk.start + second)
        change(&situation)
        return situation
    }

    // MARK: Over

    @Test("A request is over in the way it has ended, and one that was cut off with the program was interrupted")
    func endings() throws {
        #expect(try situation(at: 900).arrival == .over(.completed, at: Talk.start + 500, took: 500))
        let interrupted = try situation([Talk.prompt("Go", at: 0), Talk.interruption(at: 60)], at: 900)
        #expect(interrupted.work == .waiting(since: Talk.start + 60))
        #expect(interrupted.arrival == .over(.interrupted, at: Talk.start + 60, took: 60))

        var resumed = SessionRecord.State()
        resumed.take(try event("SessionStart", #""source": "resume""#), at: Talk.start + 800)
        let open = [Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Bash", "t"), at: 30)]
        #expect(try situation(open, resumed, at: 900).arrival == .over(.interrupted, at: Talk.start + 30, took: 30))
        #expect(
            try situation(Self.done, resumed, at: 900).arrival == .over(.completed, at: Talk.start + 500, took: 500))
        #expect(try situation(open, at: 900).work == .tool("running a command", others: 0, since: Talk.start + 30))
        #expect(try situation([], at: 900).arrival == nil)
    }

    @Test("A turn whose answer ends in another way than most is over when the hook says so, and not before")
    func unusualEnd() throws {
        let lines = [Talk.prompt("Go", at: 0), Talk.answer("m1", at: 500, stop: "refusal")]
        #expect(try situation(lines, at: 600).work == .thinking(since: Talk.start))
        let over = try situation(lines, try stop(), at: 600)
        #expect(over.work == .waiting(since: Talk.start + 501))
        #expect(over.arrival == .over(.completed, at: Talk.start + 501, took: 501))
        // What the hook has heard of an earlier turn says nothing about this one.
        let next = lines + [Talk.prompt("More", at: 550)]
        #expect(try situation(next, try stop(), at: 600).work == .thinking(since: Talk.start + 550))
        // A moment later, Claude Code has noted the end, too.
        let whole = [lines[0], Talk.launch("a", at: 400), lines[1], Talk.turn(at: 501.2)]
        for (lines, end) in [(Array(whole.dropLast()), 501), (whole, 501.2)] {
            let waiting = try situation(lines, try stop([command("a")]), at: 600)
            #expect(waiting.work == .background("Run a", others: 0, since: Talk.start + end))
            #expect(
                try situation(lines, try stop([], [everyTenMinutes]), at: 600).work
                    == .scheduled(since: Talk.start + end))
        }
    }

    @Test("When the user stops an agent, Claude goes on with what it was for, and the time goes on, too")
    func stoppedAgent() throws {
        // As recorded: Claude Code tells Claude something else before it tells of the agent.
        let launch =
            Talk.result(of: "t", at: 2).dropLast()
            + #","toolUseResult":{"status":"async_launched","agentId":"a5"}}"#
        let lines = [
            Talk.prompt("Go", at: 0), String(launch), Talk.answer("m1", at: 4, stop: "end_turn"),
            Talk.turn(agents: 1, at: 5),
            Talk.prompt("<system-reminder>Bash was used</system-reminder>", at: 12),
            Talk.notification([("a5", "killed")], at: 12), Talk.answer("m2", at: 14, stop: "end_turn"),
        ]
        #expect(try situation(lines, at: 20).arrival == .over(.completed, at: Talk.start + 14, took: 14))
    }

    @Test("A hook that comes late says nothing about the message that was sent in the meantime")
    func lateHook() throws {
        // It was waiting in the queue, so Claude has gone on with it at once. The hook has come at 501.
        let queued = Self.done + [Talk.prompt("And that", at: 500.2)]
        #expect(try situation(queued, try stop(), at: 505).work == .thinking(since: Talk.start + 500.2))
        let atWork = queued + [Talk.answer("m2", Talk.use("Bash", "t"), at: 500.9)]
        #expect(
            try situation(atWork, try stop(), at: 505).work
                == .tool("running a command", others: 0, since: Talk.start + 500.9))
    }

    // MARK: Commands in the background

    @Test("Whoever waits for commands is told by when others like them were done, counted from their beginning")
    func commands() throws {
        let record = try stop([command("a"), command("b")])
        let waiting = try situation(Self.done, record, at: 520) {
            $0.commandsBegan = ["a": Talk.start + 400, "b": Talk.start + 510]
            $0.past = [.command: [[], Self.past], .request: [[1, 1, 1]]]
        }
        #expect(waiting.work == .background("Run a", others: 1, since: Talk.start + 500))
        #expect(waiting.arrival == .expected(in: 280, .similar(.command, 3, of: 3), .good))
    }

    @Test("A command that takes longer than nearly all others is waited for by a rough guess, but not for ever")
    func longCommand() throws {
        let long = { (time: Double, past: [Double]) in
            try situation(Self.done, try stop([command("a")]), at: time) {
                $0.commandsBegan = ["a": Talk.start + 100]
                $0.past = [.command: [past]]
            }
        }
        #expect(try long(699, Self.past).work == .background("Run a", others: 0, since: Talk.start + 500))
        #expect(try long(699, Self.past).arrival == .expected(in: 3 * 599, .guess(.enough), .warning))
        // After ten minutes, it is most likely a server, unless others have taken as long.
        let server = Arrival.over(.completed, at: Talk.start + 500, took: 500, beside: ["Run a"])
        #expect(try long(700, Self.past).work == .waiting(since: Talk.start + 500))
        #expect(try long(700, Self.past).arrival == server && long(700, []).arrival == server)
        #expect(
            try long(1000, [1200, 1300, 1400]).work == .background("Run a", others: 0, since: Talk.start + 500))
    }

    @Test("One from before the request that nobody can say anything about can be a server, and nobody waits for that")
    func server() throws {
        let record = try stop([command("a")])
        let later = { (began: Double, past: [Double]) in
            try situation(Self.done, record, at: 1000) {
                $0.commandsBegan = ["a": Talk.start + began]
                $0.past = [.command: [past]]
            }
        }
        #expect(try later(-90, Self.past).work == .waiting(since: Talk.start + 500))
        #expect(
            try later(-90, Self.past).arrival == .over(.completed, at: Talk.start + 500, took: 500, beside: ["Run a"]))
        // So can one of which nothing is known yet, one that nobody has seen begin, and one that goes on when nobody
        // knows since when the request does.
        let over = Arrival.over(.completed, at: Talk.start + 500, took: 500, beside: ["Run a"])
        #expect(try later(-90, []).arrival == over)
        let unseen = try situation(Self.done, record, at: 1000) {
            ($0.commandsBegan, $0.past) = ([:], [.command: [[7000, 8000, 9000]]])
        }
        #expect(unseen.arrival == over)
        let unknown = try situation(Self.done, record, at: 1000) { $0.request = nil }
        #expect(unknown.arrival == .over(.completed, at: Talk.start + 500, took: nil, beside: ["Run a"]))
        // As long as others took as long, it may be a long command from before a small question.
        #expect(try later(-90, [2000, 3000, 4000]).work == .background("Run a", others: 0, since: Talk.start + 500))
        // Something else that belongs to the request is waited for all the same.
        let both = try situation(Self.done, try stop([command("a"), command("b")]), at: 520) {
            $0.commandsBegan = ["a": Talk.start - 5000, "b": Talk.start + 510]
            $0.past = [.command: [Self.past]]
        }
        #expect(both.work == .background("Run b", others: 0, since: Talk.start + 500))
        #expect(both.arrival == .expected(in: 190, .similar(.command, 7, of: 9), .good))
    }

    @Test("What the user has stopped since the end of the turn is not waited for")
    func stoppedCommand() throws {
        let lines = [
            Talk.prompt("Go", at: 0), Talk.launch("a", at: 10), Talk.answer("m1", at: 500, stop: "end_turn"),
            Talk.turn(at: 501),
        ]
        let record = try stop([command("a")])
        #expect(try situation(lines, record, at: 600).work == .background("Run a", others: 0, since: Talk.start + 500))
        // This is only noted in the file, and Claude hears of it with the next message.
        let note = Talk.queued(Talk.notification([("a", "killed")], at: 700))
        let over = try situation(lines + [note], record, at: 800)
        #expect(over.work == .waiting(since: Talk.start + 500))
        #expect(over.arrival == .over(.completed, at: Talk.start + 500, took: 500))
    }

    // MARK: Rounds

    private func round(_ second: Double, delay: Double = 0) -> Arrival {
        .round(.init(time: Talk.start + second, delay: delay))
    }

    @Test("The first round is when Claude Code has said, and each later one goes by the one before it")
    func rounds() throws {
        // At 22:30:12, and then every ten minutes.
        let made = [Talk.prompt("Go", at: 0), Talk.schedule("c", first: 1012, at: 5)] + Self.done.dropFirst()
        let record = try stop([], [everyTenMinutes])
        for second in [502, 1012, 1030, 90_000.0] {
            #expect(try situation(made, record, at: second).work == .scheduled(since: Talk.start + 500))
            // One that comes again and again can only be late: nothing but Claude can end it.
            #expect(try situation(made, record, at: second).arrival == round(1012))
        }
        let later = made + [Talk.round(of: "c", at: 1012), Talk.answer("m2", at: 1020, stop: "end_turn")]
        var next = record
        next.take(
            try event("Stop", #""background_tasks": [], "session_crons": [\#(everyTenMinutes)]"#), at: Talk.start + 1021
        )
        #expect(try situation(later, next, at: 1100).arrival == round(1612))
    }

    @Test("A round that is sent along with something else counts, too: Claude Code notes when it is time for one")
    func roundWithoutLine() throws {
        let made = [Talk.prompt("Go", at: 0), Talk.schedule("c", first: 1012, at: 5)] + Self.done.dropFirst()
        let later =
            made + [
                Talk.due("c", at: 1012), Talk.prompt("And?", at: 1013), Talk.answer("m2", at: 1020, stop: "end_turn"),
            ]
        var next = try stop([], [everyTenMinutes])
        next.take(
            try event("Stop", #""background_tasks": [], "session_crons": [\#(everyTenMinutes)]"#), at: Talk.start + 1021
        )
        #expect(try situation(later, next, at: 1100).arrival == round(1612))
        // The only round of another one does not turn into one in a year.
        let once = #"{"id": "w", "schedule": "30 22 14 11 *", "recurring": false}"#
        #expect(
            try situation(Self.done + [Talk.due("w", at: 1000)], try stop([], [once]), at: 1001).arrival == round(1000))
    }

    @Test("When Claude was busy at the time of a round, it is due as soon as the turn is over")
    func missedRound() throws {
        let made = [Talk.prompt("Go", at: 0), Talk.schedule("c", first: 412, at: 5)] + Self.done.dropFirst()
        #expect(try situation(made, try stop([], [everyTenMinutes]), at: 502).arrival == round(412))
        // Where nobody has seen it being made, it was there before the request.
        #expect(
            try situation(Self.done, try stop([], [everyTenMinutes]), at: 502).arrival == round(400, delay: 300))
    }

    @Test("What runs every five minutes goes by the time of its last round")
    func everyFiveMinutes() throws {
        let every = #"{"id": "c", "schedule": "*/5 * * * *", "recurring": true}"#
        let lines = [
            Talk.prompt("Go", at: 0), Talk.schedule("c", first: 290, at: 5), Talk.answer("m1", at: 8, stop: "end_turn"),
            Talk.round(of: "c", at: 480), Talk.answer("m2", at: 500, stop: "end_turn"),
        ]
        #expect(try situation(lines, try stop([], [every]), at: 740).arrival == round(480 + 285))
    }

    @Test("One that comes only once was called off when it does not come, and then the others count")
    func calledOff() throws {
        let once = #"{"id": "w", "schedule": "30 22 14 11 *", "recurring": false}"#
        // 22:30 is 1000 seconds after the start.
        for second in [502, 1000, 1060.0] {
            #expect(try situation(Self.done, try stop([], [once]), at: second).arrival == round(1000))
        }
        #expect(try situation(Self.done, try stop([], [once]), at: 1061).work == .waiting(since: Talk.start + 500))
        let daily = #"{"id": "d", "schedule": "0 9 * * *", "recurring": true}"#
        let both = try stop([], [daily, once])
        #expect(try situation(Self.done, both, at: 1060).arrival == round(1000))
        #expect(try situation(Self.done, both, at: 1061).arrival == round(38_800, delay: 1800))
        // It was due while Claude was busy.
        let past = #"{"id": "w", "schedule": "20 22 14 11 *", "recurring": false}"#
        #expect(try situation(Self.done, try stop([], [past]), at: 560).arrival == round(400))
        #expect(try situation(Self.done, try stop([], [past]), at: 561).work == .waiting(since: Talk.start + 500))
    }

    @Test("When nobody can read a schedule, the next round has no time, and one that can be read comes first")
    func unknownRound() throws {
        let unknown = #"{"id": "u"}"#
        let alone = try situation(Self.done, try stop([], [unknown]), at: 90_000)
        #expect(alone.work == .scheduled(since: Talk.start + 500))
        #expect(alone.arrival == .round(nil))
        #expect(
            try situation(Self.done, try stop([], [unknown, everyTenMinutes]), at: 510).arrival
                == round(400, delay: 300))
    }

    @Test("When a session is taken up again, its schedules go on, but not those that were ended with it")
    func roundsAfterResuming() throws {
        let once = #"{"id": "w", "schedule": "0 23 14 11 *", "recurring": false}"#
        let arrival = { (schedule: String, more: [String], second: Double) in
            var record = try stop([command("a")], [schedule])
            let (event, time) = try start(at: second)
            record.take(event, at: time)
            let lines = [Talk.prompt("Go", at: 0)] + more + Self.done.dropFirst()
            return try situation(lines, record, at: second + 10).arrival
        }
        let over = Arrival.over(.completed, at: Talk.start + 500, took: 500)
        // The next time after the start of the program is 22:40, which is 1600 seconds after that of the conversation.
        #expect(try arrival(everyTenMinutes, [], 1300) == round(1600, delay: 300))
        #expect(try arrival(everyTenMinutes, [Talk.schedule("c", first: 1012, at: 5)], 1300) == round(1612))
        #expect(try arrival(everyTenMinutes, [Talk.schedule("c", first: 1612, at: 5)], 1300) == round(1612))
        #expect(try arrival(everyTenMinutes, [Talk.unscheduling(["c"])], 1300) == over)
        #expect(try arrival(everyTenMinutes, [Talk.unscheduling(["x"])], 1300) == round(1600, delay: 300))
        // What was missed in the meantime does not come anymore.
        #expect(try arrival(everyTenMinutes, [Talk.round(of: "c", at: 412)], 3000) == round(3400, delay: 300))
        let known = [Talk.schedule("c", first: 412, at: 5), Talk.round(of: "c", at: 412)]
        #expect(try arrival(everyTenMinutes, known, 3000) == round(3412))
        // 23:00 is 2800 seconds after the start. A loop that sets its own pace is not there again.
        #expect(try arrival(once, [Talk.schedule("w", first: 2800, at: 5)], 1300) == round(2800))
        #expect(try arrival(once, [Talk.schedule("w", first: 1200, at: 5)], 1300) == over)
        #expect(try arrival(once, [], 1300) == over)
    }

    @Test("With the first turn after that, everything is as it was before")
    func turnAfterResuming() throws {
        var record = try stop([], [everyTenMinutes])
        let (event, time) = try start(at: 1300)
        record.take(event, at: time)
        let lines = Self.done + [Talk.prompt("And?", at: 1400), Talk.answer("m2", at: 1410, stop: "end_turn")]
        #expect(try situation(lines, record, at: 1420).work == .waiting(since: Talk.start + 1410))
        // The last round was two days ago, and the first one before that.
        var loop = record
        loop.take(
            try self.event("Stop", #""background_tasks": [], "session_crons": [\#(everyTenMinutes)]"#),
            at: Talk.start + 1411)
        for former in [[], [Talk.round(of: "c", at: 412)]] {
            let lines = [Talk.schedule("c", first: 412, at: 5)] + former + lines
            #expect(try situation(lines, loop, at: 1420).arrival == round(1612))
        }
        let once = #"{"id": "w", "schedule": "0 23 14 11 *", "recurring": false}"#
        record.take(
            try self.event("Stop", #""background_tasks": [], "session_crons": [\#(once)]"#), at: Talk.start + 1411)
        #expect(try situation(lines, record, at: 1420).arrival == round(2800))
    }

    // MARK: Usage limits

    /// The limit is reached 200 seconds after the start, and resets 2800 seconds after it.
    private static let limited = [Talk.prompt("Go", at: 0), Talk.refusal(at: 200), Talk.wait(at: 200)]
    private static let paused = CurrentWork.paused(.limit, since: Talk.start + 200)
    private static let reset = Arrival.pause(until: Talk.start + 2800)

    @Test("While a usage limit is reached, Claude goes on when it resets, whatever comes in until then")
    func limit() throws {
        let last = [Talk.prompt("Go", at: 0), Talk.answer("m1", at: 200, stop: "end_turn"), Talk.wait(at: 200)]
        let early = [Self.limited[0], Self.limited[2], Self.limited[1]]
        let report = Talk.notification([("a", "completed")], at: 300)
        let filed = [Talk.filed(report), Talk.filed(Talk.round(of: "c", at: 400))]
        for start in [Self.limited, last, early] {
            for lines in [start, start + filed, start + [report, Talk.refusal(at: 301)] + filed] {
                let situation = try situation(lines, try stop([command("a")], [everyTenMinutes]), at: 510) {
                    $0.agents = [15]
                }
                #expect(situation.work == Self.paused)
                #expect(situation.arrival == Self.reset)
            }
        }
        #expect(!Self.paused.isActive)
        // Where some of it is left, a report can still set Claude to work.
        let working = Self.limited + [report, Talk.answer("m2", Talk.use("Bash", "t"), at: 310)]
        #expect(try situation(working, at: 320).work == .tool("running a command", others: 0, since: Talk.start + 310))
    }

    @Test("It is over when Claude Code does not wait anymore, or has not gone on some minutes after the reset")
    func endOfALimit() throws {
        let over = Arrival.over(.stopped, at: Talk.start + 200, took: 200)
        let arrival = { (lines: [String], second: Double) in try situation(Self.limited + lines, at: second).arrival }
        #expect(try arrival([], 3100) == Self.reset)
        #expect(try arrival([], 3101) == over)
        #expect(try situation(Self.limited, at: 3101).work == .waiting(since: Talk.start + 200))
        #expect(try arrival([Talk.notice("Automatic continue cancelled · x", at: 210)], 220) == over)
        // What the user sends ends it only when it gets through.
        let sent = [Talk.prompt("And?", at: 210)]
        #expect(try arrival(sent + [Talk.refusal(at: 212)], 220) == Self.reset)
        #expect(
            try arrival(sent + [Talk.refusal("server_error", at: 212)], 220)
                == .over(.stopped, at: Talk.start + 212, took: 2))
        #expect(
            try arrival(sent + [Talk.answer("m2", at: 212, stop: "end_turn")], 220)
                == .over(.completed, at: Talk.start + 212, took: 2))
        // Another notice says it more exactly.
        #expect(try arrival([Talk.wait(until: "1am", at: 210)], 220) == .pause(until: Talk.start + 10_000))
        // It is called off with the program, also when that could not say so anymore.
        var resumed = SessionRecord.State()
        let (event, time) = try start(at: 800)
        resumed.take(event, at: time)
        #expect(try situation(Self.limited, resumed, at: 900).work == .waiting(since: Talk.start + 200))
        #expect(try situation(Self.limited, resumed, at: 900).arrival == over)
        // Nobody can read when it resets.
        let unknown = Array(Self.limited.dropLast()) + [Talk.wait(until: "sunrise", at: 200)]
        for second in [210, 90_000.0] { #expect(try situation(unknown, at: second).arrival == .pause(until: nil)) }
        let answered =
            unknown + [
                Talk.notification([("a", "completed")], at: 2900), Talk.answer("m2", at: 2910, stop: "end_turn"),
            ]
        #expect(
            try situation(answered, at: 2920).arrival
                == .over(.completed, at: Talk.start + 2910, took: 2910, paused: 2700))
        let read = Self.limited + answered.suffix(2)
        #expect(try situation(read, at: 2920).arrival == Self.reset)
    }

    @Test("A wait ends with the program, and one that somebody picks after that is another one")
    func limitAndProgram() throws {
        var record = try stop([], [everyTenMinutes])
        let (event, time) = try start(at: 800)
        record.take(event, at: time)
        let start = [Talk.prompt("Go", at: 0), Talk.schedule("c", first: 1012, at: 5)] + Self.limited.dropFirst()
        let picked = Talk.prompt(
            "<local-command-stdout>Claude Code will continue automatically at 11pm. Keep it open.</local-command-stdout>",
            at: 850)
        let waiting = try situation(start + [picked], record, at: 860)
        #expect(waiting.work == .paused(.limit, since: Talk.start + 850))
        #expect(waiting.arrival == Self.reset)
        // It does not come back when a round goes through, for example with another account.
        let round = [Talk.round(of: "c", at: 1012), Talk.answer("m2", at: 1100, stop: "end_turn")]
        record.take(
            try self.event("Stop", #""background_tasks": [], "session_crons": [\#(everyTenMinutes)]"#),
            at: Talk.start + 1101)
        #expect(try situation(start + round, record, at: 1110).arrival == self.round(1612))
    }

    @Test(
        "The next wait begins when it begins, and its end is read from there",
        arguments: [(45_000.0, "11am", 46_000.0), (90_000, "1am", 96_400)])
    func nextLimit(began: Double, end: String, reset: Double) throws {
        let later = [
            Talk.round(of: "c", at: 36_600), Talk.answer("m2", at: 40_000, stop: "end_turn"),
            Talk.round(of: "c", at: began - 900), Talk.refusal(at: began), Talk.wait(until: end, at: began),
        ]
        let situation = try situation(Self.limited + later, at: began + 5)
        #expect(situation.work == .paused(.limit, since: Talk.start + began))
        #expect(situation.arrival == .pause(until: Talk.start + reset))
    }

    @Test("When the limit has reset, it is still the same request, and the time in between was no work on it")
    func continuation() throws {
        let lines = Self.limited + [Talk.continuation(at: 2875)]
        // Claude has worked on it for 200 seconds before that, and for 10 since then.
        let going = try situation(lines, at: 2885) { $0.past = [.request: [[100, 250, 300, 400]]] }
        #expect(going.work == .thinking(since: Talk.start + 2875))
        #expect(going.arrival == .expected(in: 190, .similar(.request, 3, of: 3), .good))
        let end = try situation(lines + [Talk.answer("m2", at: 3000, stop: "end_turn")], at: 3010)
        #expect(end.arrival == .over(.completed, at: Talk.start + 3000, took: 3000, paused: 2675))
        // A round that was due in between does not come anymore. The next one is at 23:10.
        var record = SessionRecord.State()
        let event = try event("Stop", #""background_tasks": [], "session_crons": [\#(everyTenMinutes)]"#)
        record.take(event, at: Talk.start + 3001)
        let over = lines + [Talk.answer("m2", at: 3000, stop: "end_turn")]
        #expect(try situation(over, record, at: 3010).arrival == round(3400, delay: 300))
    }

    @Test("After an error, Claude Code tries again for a goal, and until then nobody waits for the user")
    func retry() throws {
        let lines = [Talk.prompt("Go", at: 0), Talk.refusal("server_error", at: 200), Talk.retry(at: 200)]
        let waiting = try situation(lines, at: 210)
        #expect(waiting.work == .paused(.retry, since: Talk.start + 200))
        #expect(waiting.arrival == .pause(until: Talk.start + 260))
        #expect(try situation(lines, at: 561).work == .waiting(since: Talk.start + 200))
        // It begins with a report, and is still the same request.
        let again = lines + [Talk.checkIn(at: 262)]
        #expect(try situation(again, at: 270).work == .thinking(since: Talk.start + 262))
        let done = try situation(again + [Talk.answer("m2", at: 280, stop: "end_turn")], at: 290)
        #expect(done.work == .waiting(since: Talk.start + 280))
        #expect(done.arrival == .over(.completed, at: Talk.start + 280, took: 280, paused: 62))
    }

    // MARK: Agents and everything else

    @Test("What is going to end comes first, then what is going to begin, and then what nobody can know")
    func order() throws {
        let all = [monitor, command("a")]
        #expect(try situation(Self.done, try stop(all, [everyTenMinutes]), at: 510).work?.label == "Run a")
        #expect(
            try situation(Self.done, try stop([monitor], [everyTenMinutes]), at: 510).work
                == .scheduled(since: Talk.start + 500))
        let watching = try situation(Self.done, try stop([monitor, monitor]), at: 510)
        #expect(watching.work == .background("the log", others: 1, since: Talk.start + 500))
        #expect(watching.arrival == .news)

        let agents = try situation(Self.done, try stop(all, [everyTenMinutes]), at: 510) {
            $0.agents = [15, 90]
            $0.past = [.agent: [Self.past]]
        }
        #expect(agents.work == .agents(since: Talk.start + 500))
        #expect(agents.arrival == .expected(in: 310, .similar(.agent, 3, of: 3), .good))
        // The command goes on for longer than they do.
        let both = try situation(Self.done, try stop([command("a")]), at: 510) {
            $0.agents = [15]
            $0.past = [.agent: [Self.past], .command: [[7000, 8000, 9000]]]
        }
        #expect(both.work == .agents(since: Talk.start + 500))
        #expect(both.arrival == .expected(in: 8980, .similar(.command, 3, of: 3), .good))
    }

    @Test("What a hook has told of an earlier turn does not count")
    func olderTurn() throws {
        let more = Self.done + [Talk.prompt("More", at: 600), Talk.answer("m2", at: 700, stop: "end_turn")]
        let record = try stop([command("a"), monitor], [everyTenMinutes])
        #expect(try situation(more, record, at: 710).work == .waiting(since: Talk.start + 700))
        let later = try situation(more, record, at: 710) { $0.commandsBegan = ["a": Talk.start - 9000] }
        #expect(later.arrival == .over(.completed, at: Talk.start + 700, took: 100))
        // Whoever waits for agents by then does not wait for it, too.
        let agents = try situation(more, record, at: 710) {
            $0.agents = [15]
            $0.past = [.agent: [Self.past], .command: [[7000, 8000, 9000]]]
        }
        #expect(agents.arrival == .expected(in: 185, .similar(.agent, 7, of: 9), .good))
    }

    // MARK: Plans

    @Test("What was counted says more than earlier requests, in the color of the step at hand")
    func plans() throws {
        let plan = Plan(done: 5, total: 8, unit: "", began: Talk.start, lastDone: Talk.start + 500, changes: 5)
        let arrival = { (second: Double, prompt: Double, isKnown: Bool) in
            try situation([Talk.prompt("Go", at: prompt), Talk.answer("m1", at: prompt + 1)], at: second) {
                $0.plans = [Plan(done: 0, total: 2, unit: "", began: 0, lastDone: 0, changes: 0), plan]
                $0.past = [.request: [[5000, 5000, 5000]]]
                if !isKnown { $0.request = nil }
            }.arrival
        }
        #expect(try arrival(500, 0, true) == .expected(in: 300, .plan(plan, each: 100), .good))
        // The step at hand takes longer than the others, and slows everything down.
        #expect(try arrival(660, 0, true) == .expected(in: 220, .plan(plan, each: 110), .warning))
        // The agents work on it, too.
        let agents = try situation([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 1, stop: "end_turn")], at: 500) {
            ($0.plans, $0.agents) = ([plan], [30])
        }
        #expect(agents.arrival == .expected(in: 300, .plan(plan, each: 100), .good))
        // Of two that both know a pace, it is the one that was counted more often.
        let rough = Plan(done: 1, total: 2, unit: "steps", began: Talk.start, lastDone: Talk.start + 450, changes: 1)
        for plans in [[rough, plan], [plan, rough]] {
            let both = try situation([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 1)], at: 500) { $0.plans = plans }
            #expect(both.arrival == .expected(in: 300, .plan(plan, each: 100), .good))
        }
        // It was for another request.
        #expect(try arrival(1000, 900, true) == .expected(in: 4900, .similar(.request, 3, of: 3), .good))
        // As long as nobody knows when this one has begun, it is as old as what was read of it.
        #expect(try arrival(9000, 0, false) == .expected(in: 27_000, .guess(.enough), .warning))
        #expect(
            try situation(at: 900) { $0.request = nil }.arrival == .over(.completed, at: Talk.start + 500, took: nil))
    }

    @Test("A request that ends with steps left is not completed, unless they are those of another one")
    func unfinished() throws {
        let steps = { (done: Int, last: Double) in
            Plan(done: done, total: 5, unit: "steps", began: Talk.start, lastDone: Talk.start + last, changes: done)
        }
        let arrival = { (plan: Plan, lines: [String]) in try situation(lines, at: 900) { $0.plans = [plan] }.arrival }
        let end = Talk.start + 500
        let left = steps(2, 300)
        #expect(try arrival(left, Self.done) == .over(.completed, at: end, took: 500, unfinished: left))
        #expect(try arrival(steps(5, 300), Self.done) == .over(.completed, at: end, took: 500))
        #expect(try arrival(steps(2, -10), Self.done) == .over(.completed, at: end, took: 500))
        // Nobody has asked for it here, as far as anybody knows.
        let unknown = try situation(at: 900) { ($0.plans, $0.request) = ([left], nil) }
        #expect(unknown.arrival == .over(.completed, at: end, took: nil))
    }

    @Test("What Claude has counted on the way can be out of date by the end, but not what it says last")
    func lastWords() throws {
        let said = { (time: Double) in
            Plan(
                done: 7, total: 12, unit: "files", began: Talk.start, lastDone: Talk.start + 300, changes: 7,
                lastSaid: Talk.start + time)
        }
        let arrival = { (plan: Plan) in try situation(at: 900) { $0.plans = [plan] }.arrival }
        let end = Talk.start + 500
        #expect(try arrival(said(500)) == .over(.completed, at: end, took: 500, unfinished: said(500)))
        #expect(try arrival(said(499)) == .over(.completed, at: end, took: 500))
    }

    @Test("Work goes on where it was left: a report counts from the message, and what is still running is waited for")
    func reports() throws {
        let lines = [
            Talk.prompt("Go", at: 0), Talk.launch("a", at: 10), Talk.launch("b", at: 11),
            Talk.answer("m1", at: 20, stop: "end_turn"),
            Talk.notification([("a", "completed")], at: 400), Talk.answer("m2", at: 420, stop: "end_turn"),
        ]
        var record = SessionRecord.State()
        record.take(try event("Stop", #""background_tasks": [\#(command("b"))]"#), at: Talk.start + 421)
        let waiting = try situation(lines, record, at: 600) {
            $0.commandsBegan = ["b": Talk.start + 11]
            $0.past = [.command: [Self.past]]
        }
        // It has outlived all others, but not the message it was started for.
        #expect(waiting.work == .background("Run b", others: 0, since: Talk.start + 420))
        // The same when nothing is known about others.
        #expect(
            try situation(lines, record, at: 600) { $0.commandsBegan = ["b": Talk.start + 11] }.arrival
                == .expected(in: 3 * 589, .guess(.nothing), .warning))
        let end =
            lines + [Talk.notification([("b", "completed")], at: 2000), Talk.answer("m3", at: 2010, stop: "end_turn")]
        #expect(try situation(end, at: 2020).arrival == .over(.completed, at: Talk.start + 2010, took: 2010))
        // Only the time since the report is compared with other requests.
        let atIt = try situation(Array(end.dropLast()), at: 2005) { $0.past = [.request: [[60, 60, 60]]] }
        #expect(atIt.arrival == .expected(in: 55, .similar(.request, 3, of: 3), .good))
        // What was counted before the report was counted for the same message.
        let plan = Plan(done: 5, total: 8, unit: "", began: Talk.start, lastDone: Talk.start + 300, changes: 5)
        let counted = try situation(Array(end.dropLast()), at: 3000) { $0.plans = [plan] }
        #expect(counted.arrival == .expected(in: 1000, .plan(plan, each: 500), .critical))
    }
}

extension CurrentWork {
    fileprivate var label: String? {
        if case .background(let label, _, _) = self { label } else { nil }
    }
}
