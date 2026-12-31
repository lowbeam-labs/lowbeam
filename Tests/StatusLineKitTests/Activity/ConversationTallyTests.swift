import Foundation
import Testing

@testable import StatusLineKit

struct ConversationTallyTests {
    private final class Files {
        let folder: TemporaryFolder
        var main: String { folder.url.appending(path: "talk.jsonl").path }
        init() throws { folder = try TemporaryFolder() }

        func add(_ lines: [String], to file: String? = nil, unfinished: String = "") throws {
            let url = URL(filePath: file ?? main)
            let old = (try? Data(contentsOf: url)) ?? Data()
            try (old + Talk.data(lines) + Data(unfinished.utf8)).write(to: url)
        }
    }

    private let files: Files
    private let now = Talk.start + 1000

    init() throws { files = try Files() }

    private func read(_ tally: inout ConversationTally, agents: [String] = [], at second: Double = 1000) -> [Double] {
        defer { tally.read(agents: agents, now: Talk.start + second) }
        return tally.read(in: Scenario.calendar).requests.map(\.seconds)
    }

    @Test("Each look only reads what is new, and all of them together say the same as one")
    func incremental() throws {
        let lines = [
            Talk.prompt("Fix it", at: 700), Talk.answer("m1", Talk.use("Bash", "t1"), at: 710),
            Talk.result(of: "t1", at: 720),
            Talk.answer("m2", Talk.text("7 of 12 fixed"), at: 740, context: 3000), Talk.compaction(at: 750),
            Talk.answer("m3", Talk.use("Skill", "t2", #"{"skill": "a"}"#), at: 770, context: 500),
        ]
        var stepwise = ConversationTally(of: files.main)
        for line in lines {
            try files.add([line])
            _ = read(&stepwise)
        }
        var once = ConversationTally(of: files.main)
        _ = read(&once)
        #expect(stepwise == once)
        #expect(once.totals == ConversationTotals(compactions: 1, skills: ["a": 1], tools: ["Bash": 1, "Skill": 1]))
        #expect(once.counts.map(\.done) == [7])
        #expect(once.beginning == 0)
    }

    @Test("A look at which nothing has happened changes nothing, although macOS never measures sleep quite the same")
    func nothingNew() throws {
        try files.add([Talk.prompt("Go", at: 0)])
        var tally = ConversationTally(of: files.main)
        _ = tally.read(in: Scenario.calendar, asleep: 5, now: Talk.start + 10)
        let former = tally
        _ = tally.read(in: Scenario.calendar, asleep: 5.000_001, after: Talk.start + 10, now: Talk.start + 20)
        #expect(tally == former)
    }

    @Test("A command in the background is timed from one look to the next")
    func commands() throws {
        try files.add([Talk.launch("b7", at: 5)])
        var tally = ConversationTally(of: files.main)
        #expect(tally.read(in: Scenario.calendar).commands.isEmpty)
        #expect(tally.commands.began == ["b7": Talk.start + 5])
        try files.add([Talk.notification([("b7", "failed")], at: 65)])
        #expect(tally.read(in: Scenario.calendar).commands.map(\.seconds) == [60])
        #expect(tally.commands.began.isEmpty)
    }

    @Test("A line that is still being written counts when it is whole")
    func unfinishedLine() throws {
        let start = Talk.prompt("Go", at: 0)
        let line = Talk.answer("m1", at: 990)
        try files.add([start], unfinished: String(line.prefix(80)))
        var tally = ConversationTally(of: files.main)
        #expect(read(&tally).isEmpty)
        #expect(tally.tokensPerMinute(now: now) == 0)
        try Talk.data([start, line]).write(to: URL(filePath: files.main))
        _ = read(&tally)
        #expect(tally.tokensPerMinute(now: now) == 202)
    }

    @Test("Tokens are averaged over five minutes")
    func tokens() throws {
        try files.add([
            Talk.prompt("Go", at: 0), Talk.answer("old", at: 690, context: 90_000),
            Talk.answer("m1", at: 710, context: 2990),
            // An answer is there once for each of its parts.
            Talk.answer("m1", at: 712, context: 2990), Talk.answer("m2", at: 990, context: 5990),
        ])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.tokensPerMinute(now: now) == 1800)
        #expect(tally.tokensPerMinute(now: now + 60) == 1200)
        #expect(tally.tokensPerMinute(now: now + 600) == 0)
        // What is older than that is not even remembered.
        #expect(tally.tokensPerMinute(now: now - 100) == 1800)
    }

    @Test("A conversation that has only begun has had less than five minutes, but nothing is made of a few seconds")
    func firstTokens() throws {
        try files.add([Talk.prompt("Go", at: 880), Talk.answer("m1", at: 890, context: 8990)])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.began == Talk.start + 880)
        #expect(tally.tokensPerMinute(now: now) == 4500)
        #expect(tally.tokensPerMinute(now: Talk.start + 895) == 9000)
        #expect(tally.tokensPerMinute(now: Talk.start + 1180) == 1800)
    }

    @Test("Agents count while they are at work, and once more when they are done")
    func agents() throws {
        let agent = files.folder.url.appending(path: "agent.jsonl").path
        try files.add([Talk.prompt("Go", at: 0), Talk.answer("m1", at: 900, context: 2990)])
        // A fork begins with a copy of the conversation.
        try files.add(
            [Talk.answer("m1", at: 900, context: 2990), Talk.answer("a1", at: 950, context: 2990)], to: agent)
        var tally = ConversationTally(of: files.main)
        _ = read(&tally, agents: [agent])
        #expect(tally.tokensPerMinute(now: now) == 1200)
        try files.add([Talk.answer("a2", at: 960, context: 2990)], to: agent)
        _ = read(&tally)
        #expect(tally.tokensPerMinute(now: now) == 1800)
        try files.add([Talk.answer("a3", at: 970, context: 2990)], to: agent)
        _ = read(&tally)
        _ = read(&tally)
        #expect(tally.tokensPerMinute(now: now) == 2400)
        // Nobody looks at it anymore.
        try files.add([Talk.answer("a4", at: 980, context: 2990)], to: agent)
        _ = read(&tally)
        #expect(tally.tokensPerMinute(now: now) == 2400)
        // What it does belongs to it alone.
        #expect(tally.totals == ConversationTotals())
        #expect(tally.lastAnswerTime == Talk.start + 900)
    }

    @Test("Everybody can take a step off the task list that they share")
    func droppedSteps() throws {
        let agent = files.folder.url.appending(path: "agent.jsonl").path
        let deletion = { (step: Int) in Talk.use("TaskUpdate", "t", #"{"taskId": "\#(step)", "status": "deleted"}"#) }
        try files.add([Talk.answer("m1", deletion(1), at: 900)])
        try files.add([Talk.answer("a1", deletion(2), at: 910)], to: agent)
        var tally = ConversationTally(of: files.main)
        _ = read(&tally, agents: [agent])
        #expect(tally.dropped == ["1": Talk.start + 900, "2": Talk.start + 910])
        // What is read later can have been written earlier, and long lists are kept, too.
        try files.add([Talk.answer("a2", deletion(1), at: 850)], to: agent)
        try files.add((3...150).map { Talk.answer("d\($0)", deletion($0), at: 920) })
        let opening = { (step: Int) in Talk.use("TaskUpdate", "t", #"{"taskId": "\#(step)", "status": "pending"}"#) }
        try files.add((1...150).map { Talk.answer("o\($0)", opening($0), at: 930) })
        _ = read(&tally, agents: [agent])
        #expect(tally.dropped["1"] == Talk.start + 900)
        #expect((tally.dropped.count, tally.opened?.count) == (150, 150))
    }

    @Test("The first look at an agent only reads the end of its file, and later ones read all that is new")
    func longAgent() throws {
        let agent = files.folder.url.appending(path: "agent.jsonl").path
        let filler = Talk.result(of: "t", String(repeating: "x", count: 300_000), at: 940)
        try files.add(
            [Talk.answer("a1", at: 930, context: 2990), filler, Talk.answer("a2", at: 950, context: 2990)], to: agent)
        var tally = ConversationTally(of: files.main)
        _ = read(&tally, agents: [agent])
        #expect(tally.tokensPerMinute(now: now) == 600)
        try files.add(
            [Talk.answer("a3", at: 960, context: 2990), filler, Talk.answer("a4", at: 970, context: 2990)], to: agent)
        _ = read(&tally, agents: [agent])
        #expect(tally.tokensPerMinute(now: now) == 1800)
    }

    @Test(
        "What is going on is the last tool that has not answered, or else Claude itself",
        arguments: zip(
            1...8,
            [
                .thinking(since: Talk.start + 1), .tool("Build", others: 0, since: Talk.start + 5),
                .tool("Test", others: 1, since: Talk.start + 6), .tool("Build", others: 0, since: Talk.start + 5),
                .thinking(since: Talk.start + 40), .waiting(since: Talk.start + 50), .waiting(since: Talk.start + 50),
                .thinking(since: Talk.start + 60),
            ] as [CurrentWork]))
    func work(lineCount: Int, expected: CurrentWork) throws {
        let use = { (id: String, name: String) in Talk.use("Bash", id, #"{"description": "\#(name)"}"#) }
        let lines = [
            Talk.prompt("Go", at: 1), Talk.answer("m1", use("t1", "Build"), at: 5),
            Talk.answer("m1", use("t2", "Test"), at: 6),
            Talk.result(of: "t2", at: 30), Talk.result(of: "t1", at: 40), Talk.answer("m2", at: 50, stop: "end_turn"),
            Talk.turn(at: 51), Talk.prompt("More", at: 60),
        ]
        try files.add(Array(lines.prefix(lineCount)))
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.work == expected)
        #expect(tally.request.began == Talk.start + (lineCount == 8 ? 60 : 1))
    }

    @Test("A tool that was cut off is not at work anymore when anything else is said")
    func lostResult() throws {
        let next = [Talk.prompt("Go on", at: 60), Talk.answer("m2", at: 60)]
        for line in next {
            try? FileManager.default.removeItem(atPath: files.main)
            try files.add([Talk.prompt("Go", at: 1), Talk.answer("m1", Talk.use("Bash", "t1"), at: 5), line])
            var tally = ConversationTally(of: files.main)
            _ = read(&tally)
            #expect(tally.work == .thinking(since: Talk.start + (line == next[0] ? 60 : 1)))
        }
    }

    @Test("A compaction between two requests does not set Claude to work, and one in the middle does not end it")
    func summary() throws {
        // It can be much older than the compaction.
        let summary = Talk.prompt("This session continues…", at: 2)
            .replacing(#""isSidechain":false"#, with: #""isCompactSummary":true"#)
        try files.add([Talk.compaction(at: 19), summary])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.work == nil)
        try files.add([Talk.prompt("Go", at: 30), Talk.compaction(at: 40), summary])
        _ = read(&tally)
        #expect(tally.work == .thinking(since: Talk.start + 40))
        #expect(tally.request.began == Talk.start + 30)
        try files.add([Talk.answer("m1", at: 50, stop: "end_turn"), summary])
        _ = read(&tally)
        #expect(tally.work == .waiting(since: Talk.start + 50))
        #expect(tally.latency == 10)
    }

    @Test("A compaction is nothing that anybody has done")
    func lastActivity() throws {
        try files.add([
            Talk.prompt("Go", at: 1), Talk.answer("m1", Talk.use("Bash", "t1"), at: 5), Talk.compaction(at: 90),
        ])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.lastActivity == Talk.start + 5)
        for (line, time) in [
            (Talk.result(of: "t1", at: 95), 95), (Talk.answer("m2", at: 97), 97), (Talk.prompt("x", at: 99), 99.0),
        ] {
            try files.add([line])
            _ = read(&tally)
            #expect(tally.lastActivity == Talk.start + time)
        }
    }

    @Test(
        "When the end of a long file is one line, the count begins behind it, and what was before is known to be missing"
    )
    func longLastLine() throws {
        let line = Talk.result(of: "t1", String(repeating: "x", count: 5_000_000), at: 10)
        try files.add([Talk.compaction(at: 1)], unfinished: String(line.prefix(4_900_000)))
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.beginning == 0)
        #expect(tally.work == nil)
        try Data().write(to: URL(filePath: files.main))
        try files.add([Talk.compaction(at: 1), line, Talk.prompt("Go", at: 20)])
        _ = read(&tally)
        #expect(tally.beginning > 5_000_000)
        #expect(tally.work == .thinking(since: Talk.start + 20))
    }

    @Test(
        "An agent has ended when it has said its last word some time ago, or at once when somebody has interrupted it")
    func lastWord() throws {
        let agent = files.folder.url.appending(path: "agent.jsonl").path
        try files.add([], to: files.main)
        try files.add([Talk.prompt("Look", at: 900), Talk.answer("a1", at: 905)], to: agent)
        var tally = ConversationTally(of: files.main)
        _ = read(&tally, agents: [agent])
        #expect(tally.ending(of: agent, now: now) == nil)
        try files.add([Talk.answer("a2", at: 960, stop: "end_turn")], to: agent)
        _ = read(&tally, agents: [agent])
        #expect(tally.ending(of: agent, now: Talk.start + 991) == .completed)
        #expect(tally.ending(of: agent, now: Talk.start + 989) == nil)
        try files.add([Talk.prompt("And that", at: 995)], to: agent)
        _ = read(&tally, agents: [agent])
        #expect(tally.ending(of: agent, now: now + 100) == nil)
        try files.add([Talk.interruption(at: 997)], to: agent)
        _ = read(&tally, agents: [agent])
        #expect(tally.ending(of: agent, now: Talk.start + 997) == .interrupted)
        #expect(tally.ending(of: "another", now: now) == nil)
    }

    @Test("What has come to its end in the background is known by its ID, however it has ended")
    func landings() throws {
        try files.add([
            Talk.prompt("Go", at: 1), Talk.launch("b1", at: 2), Talk.notification([("b1", "killed")], at: 9),
            Talk.notification([("a1", "completed")], at: 12),
        ])
        var tally = ConversationTally(of: files.main)
        #expect(read(&tally).isEmpty)
        #expect(tally.landings == ["b1": Talk.start + 9, "a1": Talk.start + 12])
        #expect(tally.commands.began.isEmpty)
    }

    /// What there is to wait for after these lines, and the breaks until then, in seconds since the start.
    private func waits(_ lines: [String]) throws -> (wait: Double?, breaks: [[Double]]) {
        try? FileManager.default.removeItem(atPath: files.main)
        try files.add(lines)
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        let breaks = (tally.breaks ?? []).map { [$0.began - Talk.start, $0.ended - Talk.start] }
        return (tally.pause.flatMap { $0.isInterrupted ? nil : $0.began - Talk.start }, breaks)
    }

    @Test("A wait for a usage limit goes on until Claude Code or the user goes on, whatever comes in")
    func limitWait() throws {
        let start = [Talk.prompt("Go", at: 1), Talk.refusal(at: 50), Talk.wait(at: 51)]
        #expect(try waits(start) == (51, []))
        let refused = [Talk.notification([("b", "completed")], at: 60), Talk.refusal(at: 61), Talk.wait(at: 61)]
        let filed = [Talk.filed(Talk.round(of: "c", at: 70)), Talk.compaction(at: 80)]
        // It is refused once more, and then the time so far was a break, too.
        #expect(try waits(start + filed) == (51, []))
        #expect(try waits(start + refused + filed) == (61, [[51, 61]]))
        #expect(try waits(start + refused + filed + [Talk.continuation(at: 900)]) == (nil, [[51, 900]]))
        #expect(try waits(start + [Talk.prompt("And that", at: 90)]) == (nil, [[51, 90]]))
        #expect(try waits(start + [Talk.prompt("And that", at: 90), Talk.wait(at: 90)]) == (90, [[51, 90]]))
        // When what the user has sent is refused, too, it goes on, with or without another notice.
        let sent = start + [Talk.prompt("And that", at: 90)]
        #expect(try waits(sent + [Talk.refusal(at: 92)]) == (92, [[51, 90]]))
        #expect(
            try waits(sent + [Talk.refusal(at: 92), Talk.continuation(at: 900)]) == (nil, [[51, 90], [92, 900]]))
        let failed = sent + [Talk.refusal("server_error", at: 92)]
        #expect(try waits(failed) == (nil, [[51, 90]]))
        #expect(try waits(failed + [Talk.prompt("Again", at: 200)]) == (nil, [[51, 90], [92, 200]]))
        #expect(try waits(sent + [Talk.answer("m1", at: 92), Talk.refusal(at: 95)]) == (nil, [[51, 90]]))
        // Nobody waits for it anymore, but nobody works, either.
        let calledOff = start + [Talk.notice("Automatic continue cancelled · x", at: 60)]
        #expect(try waits(calledOff) == (nil, []))
        #expect(try waits(calledOff + [Talk.prompt("Go on", at: 3000)]) == (nil, [[50, 3000]]))
        // It can also be reached with the last words of a turn, and then a report is refused.
        let last = [Talk.prompt("Go", at: 1), Talk.answer("m1", at: 50, stop: "end_turn"), Talk.wait(at: 52)]
        #expect(try waits(last + refused + [Talk.continuation(at: 900)]) == (nil, [[52, 900]]))
        // When there was an answer all the same, nobody has waited in between.
        let working = [Talk.notification([("b", "completed")], at: 60), Talk.answer("m2", at: 70, stop: "end_turn")]
        #expect(try waits(start + working + [Talk.continuation(at: 900)]) == (nil, [[51, 60], [70, 900]]))
        #expect(try waits(start + working + [Talk.wait(at: 80)]) == (80, [[51, 60]]))
    }

    @Test(
        "An error keeps Claude from working until it goes on, whatever makes it do so",
        arguments: ["rate_limit", "server_error"])
    func stops(error: String) throws {
        let stop = [Talk.prompt("Go", at: 1), Talk.refusal(error, at: 50)]
        let report = Talk.messages([("view", nil)], at: 9000)
        for line in [
            report, Talk.notification([("b", "completed")], at: 9000), Talk.round(of: "c", at: 9000),
            Talk.prompt("Go on", at: 9000),
        ] { #expect(try waits(stop + [line]).breaks == [[50, 9000]]) }
        // That can be refused as well.
        let again = [Talk.refusal(error, at: 9001), Talk.round(of: "c", at: 20_000)]
        #expect(try waits(stop + [report] + again).breaks == [[50, 9000], [9001, 20_000]])
        // Whoever has interrupted Claude has not stopped what goes on in the background.
        #expect(try waits([Talk.prompt("Go", at: 1), Talk.interruption(at: 50), report]).breaks.isEmpty)
    }

    @Test("A break is what lies between the end of a request and the next one that the user asks for")
    func breaks() throws {
        let end = { (id: String, time: Double) in Talk.answer(id, at: time, stop: "end_turn") }
        #expect(
            try waits([
                Talk.prompt("Go", at: 1), end("m1", 50), Talk.prompt("Next", at: 90), end("m2", 95),
                Talk.interruption(at: 95), Talk.prompt("Next", at: 200),
            ]).breaks == [[50, 90], [95, 200]])
        // What is sent while Claude is at work is in a line of another kind, so this turn was cut off, with the
        // program.
        let cut = [Talk.prompt("Go", at: 1), Talk.answer("m1", Talk.use("Bash", "t"), at: 40)]
        #expect(try waits(cut + [Talk.prompt("Go on", at: 9000)]).breaks == [[40, 9000]])
        // Before a report or a round, something was going on.
        let news = [
            Talk.notification([("b", "completed")], at: 90), Talk.round(of: "c", at: 90), Talk.feedback(at: 90),
        ]
        for line in news { #expect(try waits([Talk.prompt("Go", at: 1), end("m1", 50), line]).breaks.isEmpty) }
        // A question is the user's turn, too, but no other tool is.
        for (tool, breaks) in [("AskUserQuestion", [[50.0, 90]]), ("ExitPlanMode", [[50, 90]]), ("Bash", [])] {
            let use = Talk.answer("m1", Talk.use(tool, "t1") + "," + Talk.use("Read", "t2"), at: 50)
            let answers = [Talk.result(of: "t2", at: 60), Talk.result(of: "t1", at: 90), Talk.result(of: "t1", at: 95)]
            #expect(try waits([Talk.prompt("Go", at: 1), use] + answers).breaks == breaks)
            // It can be answered while another tool is still at work.
            #expect(try waits([Talk.prompt("Go", at: 1), use, answers[1], answers[0]]).breaks == breaks)
        }
        // Two of them can be open at the same time.
        let both = Talk.answer("m1", Talk.use("AskUserQuestion", "q") + "," + Talk.use("ExitPlanMode", "p"), at: 50)
        let answers = [Talk.result(of: "q", at: 90), Talk.result(of: "p", at: 95)]
        #expect(try waits([Talk.prompt("Go", at: 1), both] + answers).breaks == [[50, 95]])
        let third = [
            Talk.result(of: "q", at: 60), Talk.answer("m1", Talk.use("AskUserQuestion", "r"), at: 65),
            Talk.result(of: "r", at: 80), Talk.result(of: "p", at: 95),
        ]
        #expect(try waits([Talk.prompt("Go", at: 1), both] + third).breaks == [[50, 95]])
        // Of too many, the shortest are forgotten, and among those the oldest.
        let night = [Talk.prompt("Go", at: 0), end("m", 5)]
        let day = (0..<120).map { 50_000 + 10 * Double($0) }.flatMap {
            [Talk.prompt("Go", at: $0), end("m\($0)", $0 + 5)]
        }
        let all = try waits(night + day).breaks
        #expect(all.count == 100)
        #expect(all.prefix(2) == [[5, 50_000], [50_205, 50_210]])
        #expect(all.last == [51_185, 51_190])
    }

    @Test("When something was at work in the background, a break was not one for everybody")
    func sharedBreaks() throws {
        let isIdle = { (lines: [String], next: String) in
            try? FileManager.default.removeItem(atPath: files.main)
            try files.add([Talk.prompt("Go", at: 1)] + lines + [next])
            var tally = ConversationTally(of: files.main)
            _ = read(&tally)
            return try #require(tally.breaks?.last).isIdle
        }
        let next = Talk.prompt("Next", at: 90)
        let end = Talk.answer("m1", at: 50, stop: "end_turn")
        #expect(try isIdle([end], next))
        #expect(try !isIdle([Talk.launch("b", at: 5), end], next))
        #expect(try isIdle([Talk.launch("b", at: 5), Talk.notification([("b", "completed")], at: 20), end], next))
        #expect(try !isIdle([end, Talk.turn(agents: 1, at: 51)], next))
        // A teammate is at work until it says that it has nothing left to do, and again when it is given something.
        let spawned = #","toolUseResult":{"status":"teammate_spawned","teammate_id":"view@session"}}"#
        let teammate: String = Talk.result(of: "t", at: 5).dropLast() + spawned
        let message = Talk.answer("m2", Talk.use("SendMessage", "s", #"{"to": "view"}"#), at: 70)
        #expect(try !isIdle([teammate, end], next))
        #expect(try !isIdle([teammate, end, Talk.messages([("view", "Half of it is done.")], at: 60), end], next))
        let rest = [Talk.messages([("other", nil), ("view", nil)], at: 60), end]
        #expect(try isIdle([teammate, end] + rest, next))
        #expect(try !isIdle([teammate, end] + rest + [message, end], next))
        // A usage limit stops it, too, but no command, not even one that ends before Claude goes on.
        let (limit, error) = (Talk.refusal(at: 50), Talk.refusal("server_error", at: 50))
        let report = Talk.messages([("view", nil)], at: 90)
        for line in [next, report] {
            #expect(try isIdle([teammate, limit], line))
            #expect(try isIdle([teammate, end, Talk.wait(at: 51)], line))
            #expect(try !isIdle([teammate, error], line))
            #expect(try !isIdle([teammate, Talk.launch("b", at: 5), limit], line))
        }
        let ended = Talk.queued(Talk.notification([("b", "completed")], at: 70))
        #expect(try !isIdle([Talk.launch("b", at: 5), limit, ended], next))
        #expect(try isIdle([Talk.launch("b", at: 5), Talk.stop("b", at: 20), limit], next))
        // Another try for a goal is no report of anybody, and until then the others can go on.
        #expect(try isIdle([error, Talk.retry(at: 51)], Talk.checkIn(at: 90)))
        #expect(try !isIdle([teammate, error, Talk.retry(at: 51)], Talk.checkIn(at: 90)))
    }

    @Test("Where something was skipped, nobody knows whether anybody still waits")
    func waitBeforeAGap() throws {
        try files.add([Talk.prompt("Go", at: 1), Talk.refusal(at: 50), Talk.wait(at: 51)])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.pause != nil)
        let filler = Talk.result(of: "t", String(repeating: "x", count: 1_000_000), at: 60)
        try files.add(Array(repeating: filler, count: 34))
        _ = read(&tally)
        #expect(tally.beginning > 0)
        #expect(tally.pause == nil)
    }

    @Test("A Stop hook that sends Claude on, and a round, give it something to think about")
    func goingOn() throws {
        let first = [Talk.prompt("Go", at: 1), Talk.answer("m1", at: 5, stop: "end_turn")]
        try files.add(first + [Talk.feedback(at: 8)])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.work == .thinking(since: Talk.start + 8))
        #expect(tally.request.asked == Talk.start + 1)
        #expect(tally.lastActivity == Talk.start + 8)
        try files.add([Talk.answer("m2", at: 10, stop: "end_turn"), Talk.round(of: "c", at: 300)])
        _ = read(&tally)
        #expect(tally.work == .thinking(since: Talk.start + 300))
        #expect(tally.rounds.last == ["c": Talk.start + 300])
        #expect(tally.lastActivity == Talk.start + 300)
    }

    @Test("Nothing goes on before the first message, and the last one is what counts")
    func turns() throws {
        var tally = ConversationTally(of: files.main)
        #expect(read(&tally).isEmpty)
        #expect(tally.work == nil)
        try files.add([Talk.prompt("Go", at: 1), Talk.prompt("And that", at: 20)])
        #expect(read(&tally).isEmpty)
        #expect(tally.request.began == Talk.start + 20)
        try files.add([Talk.answer("m1", at: 30, stop: "end_turn"), Talk.turn(at: 31)])
        #expect(read(&tally) == [10])
        // Nobody hears of it again, neither with lines that say nothing about it nor when the next one begins.
        for time in [35, 36.0] {
            try files.add([Talk.compaction(at: time)])
            #expect(read(&tally).isEmpty)
        }
        try files.add([
            Talk.prompt("More", at: 40), Talk.answer("m2", at: 45, stop: "end_turn"), Talk.prompt("x", at: 50),
        ])
        #expect(read(&tally) == [5])
    }

    @Test("An answer takes from what was said before it to its last part")
    func latency() throws {
        try files.add([
            Talk.prompt("Go", at: 0), Talk.answer("m1", at: 6), Talk.answer("m1", at: 10),
            Talk.result(of: "t", at: 100),
            Talk.answer("m2", at: 120),
        ])
        var tally = ConversationTally(of: files.main)
        #expect(tally.latency == nil)
        _ = read(&tally)
        #expect(tally.latency == 15)
        // Only the last ones say how it is now.
        for number in 0..<10 {
            let time = Double(200 + 10 * number)
            try files.add([Talk.result(of: "t", at: time), Talk.answer("n\(number)", at: time + 2)])
        }
        _ = read(&tally)
        #expect(tally.latency == 2)
    }

    @Test("A tool that answers before the last part of an answer does not make that faster")
    func overlap() throws {
        try files.add([
            Talk.prompt("Go", at: 0), Talk.answer("m1", Talk.use("Agent", "t1"), at: 3), Talk.result(of: "t1", at: 4),
            Talk.answer("m1", Talk.use("Agent", "t2"), at: 5), Talk.result(of: "t2", at: 6), Talk.answer("m2", at: 9),
        ])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.latency == 4)
    }

    @Test("The context grows since it was compacted, within the last hour, and only when there is enough to go by")
    func growth() throws {
        try files.add([Talk.answer("m0", at: 0, context: 900_000), Talk.compaction(at: 10)])
        try files.add([Talk.answer("m1", at: 100, context: 50_000), Talk.answer("m2", at: 400, context: 80_000)])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally, at: 400)
        #expect(tally.contextGrowth(now: Talk.start + 400) == nil)
        #expect(tally.contextGrowth(now: Talk.start + 700) == 50)
        #expect(tally.contextGrowth(now: Talk.start + 1600) == 20)
        _ = read(&tally, at: 3900)
        #expect(tally.contextGrowth(now: Talk.start + 3900) == nil)
    }

    @Test("Of a long file only the end is read, and it says where that begins")
    func longFile() throws {
        let filler = String(repeating: "x", count: 900_000)
        try files.add([Talk.compaction(at: 1)] + (0..<6).map { Talk.result(of: "t\($0)", filler, at: 2) })
        try files.add([Talk.compaction(at: 3), Talk.answer("m1", Talk.use("Bash", "t9"), at: 990)])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        #expect(tally.totals.compactions == 1)
        #expect(tally.beginning > 900_000)
        let known = tally.beginning
        try files.add([Talk.compaction(at: 5)])
        _ = read(&tally)
        #expect(tally.totals.compactions == 2)
        #expect(tally.beginning == known)

        // So much has come since the last look that a part of it is skipped: the count begins anew.
        try files.add((0..<40).map { Talk.result(of: "u\($0)", filler, at: 991) } + [Talk.compaction(at: 992)])
        _ = read(&tally)
        #expect(tally.totals.compactions == 1)
        #expect(tally.beginning > known)
        #expect(tally.work == .thinking(since: Talk.start + 992))
        #expect(tally.request.isCut)
    }

    @Test("A file that has become shorter is another one")
    func replacedFile() throws {
        try files.add([Talk.compaction(at: 1), Talk.compaction(at: 2), Talk.prompt("a", at: 3)])
        var tally = ConversationTally(of: files.main)
        _ = read(&tally)
        try FileManager.default.removeItem(atPath: files.main)
        _ = read(&tally)
        #expect(tally.totals.compactions == 2)
        try files.add([Talk.compaction(at: 9)])
        _ = read(&tally)
        var other = ConversationTally(of: files.main)
        _ = read(&other)
        #expect(tally == other)
    }
}
