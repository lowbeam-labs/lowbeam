import Foundation
import Testing

@testable import StatusLineKit

struct ConversationLinesTests {
    /// What happens, in words, with the seconds since the start.
    private func moments(_ lines: [String]) -> [String] {
        ConversationLines(Talk.data(lines)).moments.map { moment in
            let second = { (time: Double) in "\(Int((time - Talk.start).rounded()))" }
            return switch moment {
            case .prompt(let time): "prompt \(second(time))"
            case .input(let time, let toolUse): "input \(toolUse ?? "of Claude Code") \(second(time))"
            case .report(let sources, let time): (["report"] + sources + [second(time)]).joined(separator: " ")
            case .answer(let answer):
                "answer \(answer.id) \(second(answer.time)) \(answer.tokens) \(answer.context)"
                    + (answer.isLast ? " last" : "")
            case .toolUse(let id, let label, let time): "\(label) \(id) \(second(time))"
            case .end(let ending, let time, let agents):
                "\(ending) \(second(time))" + (agents > 0 ? " with \(agents)" : "")
            case .compaction(let time): "compaction \(second(time))"
            case .launch(let id, let isCommand, let time):
                "launch of \(id)\(isCommand ? "" : ", an agent") \(second(time))"
            case .landing(let task, let isWhole, let time):
                "\(isWhole ? "landing" : "stop") of \(task) \(second(time))"
            case .rest(let teammate): "rest of \(teammate)"
            case .resumption(let time): "resumption \(second(time))"
            case .pause(let reason, let end, let time): "pause for \(reason) until \(end) \(second(time))"
            case .pauseCalledOff: "pause called off"
            case .refusal(let time): "refusal \(second(time))"
            case .continuation(let time): "continuation \(second(time))"
            case .schedule(let id, let first): "schedule \(id) from \(second(first))"
            case .due(let id, let time): "time for \(id) \(second(time))"
            case .round(let id, let time): "round of \(id) \(second(time))"
            case .unscheduling(let id): "end of schedule \(id)"
            case .opening(let step, let time): "step \(step) opened \(second(time))"
            case .dropping(let step, let time): "step \(step) dropped \(second(time))"
            case .nap(let start, let end): "nap \(second(start)) to \(second(end))"
            }
        }
    }

    @Test("A turn is read in its order: what was said, what was done and when it was over")
    func turn() {
        let lines = [
            Talk.prompt("Fix the map", at: 1),
            Talk.answer("m1", Talk.text("I look at it."), at: 4),
            Talk.answer("m1", Talk.use("Bash", "t1", #"{"description": "Run the tests"}"#), at: 5),
            Talk.result(of: "t1", at: 65), Talk.answer("m2", Talk.text("Done."), at: 70, stop: "end_turn"),
            Talk.turn(at: 71),
        ]
        #expect(
            moments(lines) == [
                "prompt 1", "answer m1 4 1010 1000", "answer m1 5 1010 1000", "Run the tests t1 5",
                "input t1 65",
                "answer m2 70 1010 1000 last", "completed 71",
            ])
        #expect(ConversationLines(Talk.data(lines)).totals == ConversationTotals(tools: ["Bash": 1]))
    }

    @Test("What Claude Code says or does itself gives Claude nothing to do, but a skill that somebody types does")
    func commands() {
        #expect(moments([Talk.prompt("<system-reminder>Bash was used</system-reminder>", at: 1)]).isEmpty)
        #expect(moments([Talk.prompt("<command-name>/model</command-name>", at: 1)]).isEmpty)
        #expect(moments([Talk.prompt("<local-command-stdout>Set model</local-command-stdout>", at: 1)]).isEmpty)
        #expect(moments([Talk.prompt("<bash-input>ls</bash-input>", at: 1)]).isEmpty)
        #expect(moments([Talk.prompt("<bash-stdout>a</bash-stdout><bash-stderr></bash-stderr>", at: 1)]).isEmpty)
        let skill = Talk.prompt(#"<command-message>loop</command-message>\n<command-name>/loop</command-name>"#, at: 1)
        #expect(moments([skill]) == ["prompt 1"])
        #expect(ConversationLines(Talk.data([skill, skill])).totals.skills == ["loop": 2])
    }

    @Test("Skills count once, whoever has called for them")
    func skills() {
        let used = Talk.answer("m1", Talk.use("Skill", "t1", #"{"skill": "swiftui"}"#), at: 1)
        // Claude Code writes down what a skill says as if it was typed, but marks that.
        let loaded = Talk.prompt(
            "<command-message>swiftui</command-message> <command-name>/swiftui</command-name>", at: 2
        )
        .replacing(#""isSidechain":false"#, with: #""isMeta":true"#)
        #expect(ConversationLines(Talk.data([used, loaded])).totals.skills == ["swiftui": 1])
        #expect(moments([loaded]) == ["input of Claude Code 2"])
    }

    @Test("An interruption and an error of the API end a turn, too")
    func otherEnds() {
        let interruption = Talk.prompt("", at: 3)
            .replacing(#""content":"""#, with: #""content":[{"type":"text","text":"[Request interrupted by user]"}]"#)
        #expect(moments([interruption]) == ["interrupted 3"])
        #expect(moments([Talk.refusal(at: 4)]) == ["refusal 4", "stopped 4"])
        #expect(moments([Talk.refusal("server_error", at: 4)]) == ["stopped 4"])
    }

    @Test("Claude Code says until when it waits before it goes on, and when it does not anymore")
    func pauses() {
        let printed = { (text: String) in
            Talk.prompt("<local-command-stdout>\(text)</local-command-stdout>", at: 7)
        }
        #expect(moments([Talk.wait(until: "7:30pm", at: 7)]) == ["pause for limit until 7:30pm 7"])
        #expect(
            moments([Talk.notice("Usage limit reached again · set to continue automatically at 1pm", at: 7)])
                == ["pause for limit until 1pm 7"])
        // One that somebody has picked.
        let picked =
            "Claude Code will continue automatically at Dec 25 at 7:53pm. Keep this session open; it may still pause."
        #expect(moments([printed(picked)]) == ["pause for limit until Dec 25 at 7:53pm 7"])
        for text in [
            "Automatic continue cancelled · /rate-limit-options to wait again",
            "Automatic continue was turned off · this task will not resume on its own",
            "Automatic continue did not run · the continuation was blocked before it reached the model",
        ] { #expect(moments([Talk.notice(text, at: 7)]) == ["pause called off"]) }
        #expect(moments([Talk.retry(in: "5 min", at: 7)]) == ["pause for retry until 5 min 7"])
        #expect(
            moments([printed("Automatic continue cancelled. Your session will wait for you instead.")])
                == ["pause called off"])
        // Other notices, what a command prints about it, and what somebody writes about it.
        for text in [
            "Usage limit reset · Continuing automatically",
            "Goal paused · usage limit reached · continues automatically when it resets",
            "Goal paused · the last turn could not finish · send a message to continue",
            "Reconnecting · retrying in 1 min",
        ] { #expect(moments([Talk.notice(text, at: 7)]).isEmpty) }
        #expect(moments([Talk.prompt("<bash-stdout>\(picked)</bash-stdout>", at: 7)]).isEmpty)
        #expect(moments([Talk.prompt(picked, at: 7)]) == ["prompt 7"])
        #expect(moments([Talk.result(of: "t", picked, at: 7)]) == ["input t 7"])
    }

    @Test("When the limit has reset, Claude Code goes on, and what only came in before that begins nothing")
    func continuation() {
        #expect(moments([Talk.continuation(at: 7)]) == ["continuation 7"])
        let report = Talk.notification([("b7", "completed")], at: 7)
        #expect(moments([Talk.filed(report)]) == ["landing of b7 7"])
        #expect(moments([Talk.filed(Talk.round(of: "c", skill: "loop", at: 7))]).isEmpty)
        #expect(moments([Talk.filed(Talk.prompt("x", at: 7))]).isEmpty)
        // Somebody can write about both.
        let quoted = #"What is \"queueTranscriptOnly\":true and \"kind\":\"auto-continuation\"?"#
        #expect(moments([Talk.prompt(quoted, at: 7)]) == ["prompt 7"])
    }

    @Test("A command in the background is known from its launch to the report about its end")
    func commandsInTheBackground() {
        let lines = [
            Talk.launch("b7x", at: 5), Talk.notification([("b7x", "completed"), ("b8", "stopped")], at: 65),
            Talk.notification([("b7x", "completed")], at: 70),
        ]
        #expect(
            moments(lines) == [
                "input t 5", "launch of b7x 5", "landing of b7x 65", "stop of b8 65", "report b7x b8 65",
                "landing of b7x 70", "report b7x 70",
            ])
        var clock = CommandClock()
        #expect(
            clock.follow(ConversationLines(Talk.data(lines)).moments)
                == [Completion(ended: Talk.start + 65, seconds: 60)])
        // When Claude stops it, only the answer of the tool says so. How it stands can be asked for, too.
        #expect(moments([Talk.stop("b7x", at: 66)]) == ["input t 66", "stop of b7x 66"])
        let look =
            Talk.result(of: "t", at: 67).dropLast()
            + #","toolUseResult":{"task":{"task_id":"b7x","status":"running"}}}"#
        #expect(moments([String(look)]) == ["input t 67"])
        // What a tool has printed about such a launch is none.
        let printed = Talk.result(of: "t2", #"{\"backgroundTaskId\":\"b9\"}"#, at: 80)
        #expect(moments([printed]) == ["input t2 80"])
    }

    @Test(
        "An agent that is left to itself is known by its ID, and a teammate by its name",
        arguments: zip(
            [
                #"{"isAsync":true,"status":"async_launched","agentId":"a0b","description":"x"}"#,
                #"{"status":"teammate_spawned","agentId":"aview-9f","teammate_id":"view@session-1","name":"view"}"#,
                #"{"status":"completed","agentId":"a0c"}"#, #"{"status":"async_launched"}"#,
                #"{"status":"teammate_spawned","agentId":"a"}"#,
                #"{"status":"async_launched","taskId":"w3","workflowName":"audit"}"#,
                #"{"taskId":"m1","timeoutMs":3600000,"persistent":false}"#, #"{"success":true,"taskId":"3"}"#,
            ],
            [
                ["launch of a0b, an agent 5"], ["launch of view, an agent 5"], [], [], [],
                ["launch of w3, an agent 5"], ["launch of m1, an agent 5"], [],
            ]))
    func agentsInTheBackground(result: String, expected: [String]) {
        let line = Talk.result(of: "t1", at: 5).dropLast() + #","toolUseResult":\#(result)}"#
        #expect(moments([String(line)]) == ["input t1 5"] + expected)
    }

    @Test("What a teammate or another session says is not what the user has asked for")
    func messagesOfOthers() {
        let message =
            #"Another Claude session sent a message:\n<teammate-message teammate_id=\"view\">\nDone.\n</teammate-message>"#
        #expect(moments([Talk.prompt(message, at: 7)]) == ["report view 7"])
        let handBack = #"Another Claude session sent a message:\n<agent-message from=\"a7\">\nDone.\n</agent-message>"#
        #expect(moments([Talk.prompt(handBack, at: 7)]) == ["report a7 7"])
        #expect(moments([Talk.prompt("Why does it say: \(message)", at: 7)]) == ["prompt 7"])
        // Several of them can come at the same time, also from those that have nothing left to do.
        #expect(
            moments([Talk.messages([("a", nil), ("view", "Half of it is done."), ("b", nil)], at: 7)])
                == ["rest of a", "rest of b", "report a view b 7"])
        // Whoever writes about such a note still has something to say.
        #expect(
            moments([Talk.messages([("a", #"It said {\"type\":\"idle_notification\"}."#)], at: 7)]) == ["report a 7"])
        // This one does not work for this session, but asks it for something.
        let other =
            #"Another Claude session sent a message:\n<cross-session-message from=\"b\">\nHelp.\n</cross-session-message>"#
        #expect(moments([Talk.prompt(other, at: 7)]) == ["prompt 7"])
    }

    @Test("A schedule is known from its first round on, and each round says which one it belongs to")
    func schedules() {
        let lines = [
            Talk.schedule("c1", first: 285, at: 5), Talk.due("c1", at: 285), Talk.round(of: "c1", at: 285),
            Talk.unscheduling(["c1", "c2"]),
        ]
        #expect(
            moments(lines) == [
                "input t 5", "schedule c1 from 285", "time for c1 285", "round of c1 285", "end of schedule c1",
                "end of schedule c2",
            ])
        // The list of all schedules does not make one.
        let list = Talk.result(of: "t", at: 9).dropLast() + #","toolUseResult":{"jobs":[{"id":"c1","nextFireAt":7}]}}"#
        #expect(moments([String(list)]) == ["input t 9"])
        let carried = Talk.unscheduling(["c2"]).replacing(#""tasks":[]"#, with: #""tasks":[{"id":"c1"}]"#)
        #expect(moments([carried]) == ["end of schedule c2"])
    }

    @Test("A round can begin with a skill, which counts like any other")
    func skillOfARound() {
        let line = Talk.round(of: "c1", skill: "health-check", at: 9)
        #expect(moments([line]) == ["round of c1 9"])
        #expect(ConversationLines(Talk.data([line, line])).totals.skills == ["health-check": 2])
    }

    @Test("Whoever is given something else to do works for that from then on, and steps are taken up and off the list")
    func messagesToOthers() {
        let lines = [
            Talk.answer("m1", Talk.use("SendMessage", "t1", #"{"to": "view", "message": "And that?"}"#), at: 5),
            Talk.answer("m2", Talk.use("TaskUpdate", "t2", #"{"taskId": "3", "status": "deleted"}"#), at: 6),
            Talk.answer("m3", Talk.use("TaskUpdate", "t3", #"{"taskId": "4", "status": "completed"}"#), at: 7),
            Talk.answer("m4", Talk.use("TaskUpdate", "t4", #"{"taskId": "4", "status": "in_progress"}"#), at: 8),
            Talk.answer("m5", Talk.use("TaskUpdate", "t5", #"{"taskId": "4", "status": "pending"}"#), at: 9),
            // Who does it, what it is called and something without an ID change nothing.
            Talk.answer("m6", Talk.use("TaskUpdate", "t6", #"{"taskId": "4", "owner": "view"}"#), at: 10),
            Talk.answer("m7", Talk.use("TaskUpdate", "t7", #"{"status": "pending"}"#), at: 11),
        ]
        #expect(
            moments(lines).filter { !$0.hasPrefix("answer") && !$0.contains(" t") } == [
                "launch of view, an agent 5", "step 3 dropped 6", "step 4 opened 8", "step 4 opened 9",
            ])
    }

    @Test("What a Stop hook says to Claude is not what the user says")
    func feedback() {
        #expect(moments([Talk.feedback(at: 7)]) == ["resumption 7"])
        #expect(moments([Talk.prompt(#"Why \"Stop hook feedback:\"?"#, at: 7)]) == ["prompt 7"])
    }

    @Test("What a tool has printed is not taken for anything else")
    func toolResults() {
        let traps = [
            #"\"type\":\"assistant\""#, "[Request interrupted by user]", "<command-name>/model</command-name>",
            #"{\"type\":\"system\",\"subtype\":\"compact_boundary\"}"#, #"{\"nextFireAt\":7,\"id\":\"c\"}"#,
            #"\"scheduledTaskId\":\"c\""#, "Stop hook feedback: no", #"{\"type\":\"session_cron_carry\"}"#,
        ]
        for trap in traps {
            #expect(moments([Talk.result(of: "t1", trap, at: 2)]) == ["input t1 2"])
        }
        let wrapped = Talk.result(of: "t1", at: 2).dropLast() + #","toolUseResult":{"type":"user","kind":"x"}}"#
        #expect(moments([String(wrapped)]) == ["input t1 2"])
    }

    @Test("Compactions and failures are counted")
    func totals() {
        let lines = [
            Talk.compaction(at: 1), Talk.compaction(at: 9),
            Talk.notification([("a1", "completed"), ("a2", "failed"), ("a-3.x", "failed")], at: 10),
            Talk.notification([("a4", "killed")], at: 11),
        ]
        let read = ConversationLines(Talk.data(lines))
        #expect(
            read.totals == .init(compactions: 2, hasFailed: ["a1": false, "a2": true, "a-3.x": true, "a4": true]))
        #expect(read.totals.failures == ["a2", "a-3.x", "a4"])
        #expect(
            moments(lines) == [
                "compaction 1", "compaction 9", "landing of a1 10", "landing of a2 10", "landing of a-3.x 10",
                "report a1 a2 a-3.x 10", "stop of a4 11", "report a4 11",
            ])
    }

    @Test("What has failed and was started again counts by its last word, also in another part")
    func lastWord() {
        let totals = { (statuses: [String]) in
            ConversationLines(Talk.data(statuses.map { Talk.notification([("a", $0)], at: 1) })).totals
        }
        #expect(totals(["failed", "completed"]).failures.isEmpty)
        #expect(totals(["completed", "failed"]).failures == ["a"])
        var parts = totals(["failed"])
        parts.add(totals(["completed"]))
        #expect(parts.failures.isEmpty)
        parts.add(totals(["failed"]))
        #expect(parts.failures == ["a"])
        // Whoever adds a later part needs to know what has failed, and nothing else.
        #expect(totals(["completed"]).beginning == ConversationTotals())
        #expect(totals(["failed"]).beginning.failures == ["a"])
    }

    @Test("Whoever writes about such reports has not ended anything")
    func writtenAbout() {
        let lines = [("", "failed"), ("the ID", "failed"), (#"([\\w.-]+)"#, "failed"), ("a", "$status")].map {
            Talk.notification([$0], at: 1)
        }
        #expect(ConversationLines(Talk.data(lines)).totals == ConversationTotals())
        #expect(moments(lines).allSatisfy { $0.hasPrefix("report ") })
    }

    @Test("What Claude says is kept with its time, and what anybody else says is not")
    func texts() {
        let lines = [
            Talk.prompt("do 3 of 4 files", at: 1), Talk.answer("m1", Talk.text("I have read 7 of 12 files"), at: 5),
            Talk.result(of: "t", "8 of 12 files", at: 6),
        ]
        let texts = ConversationLines(Talk.data(lines)).texts
        #expect(texts.map(\.text) == ["I have read 7 of 12 files"])
        #expect(texts.map(\.time) == [Talk.start + 5])
    }

    @Test(
        "Lines of other kinds, damaged ones and those without a time say nothing",
        arguments: [
            #"{"type":"ai-title","title":"x"}"#, #"{"type":"user""#, #"{"type":"assistant","message":"#, "", "nonsense",
            #"{"type":"user","message":{"content":"x"}}"#, #"{"type":"user","timestamp":"yesterday"}"#,
            #"{"type":"assistant","message":{"id":"a"}}"#,
            #"{"type":"system","subtype":"turn_duration","durationMs":5}"#,
        ])
    func otherLines(line: String) {
        let read = ConversationLines(Talk.data([line]))
        #expect(read.moments.isEmpty)
        #expect(read.totals == ConversationTotals())
    }

    @Test("A conversation has begun when its first line with a time says")
    func beginning() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "talk.jsonl")
        let beginning = { (lines: [String]) in
            try Talk.data(lines).write(to: file)
            return ConversationLines.beginning(of: file.path).map { $0 - Talk.start }
        }
        let mode = #"{"type":"mode","mode":"normal"}"#
        #expect(try beginning([mode, Talk.prompt("Go", at: 7), Talk.prompt("More", at: 90)]) == 7)
        #expect(try beginning([mode]) == nil)
        #expect(try beginning([]) == nil)
        #expect(try beginning([Talk.prompt(String(repeating: "x", count: 1_100_000), at: 7)]) == nil)
        #expect(ConversationLines.beginning(of: "/nowhere") == nil)
    }

    @Test("A time without fractions is one, too")
    func wholeSeconds() {
        let line = Talk.prompt("x", at: 0).replacing(/\.\d+Z/, with: "Z")
        #expect(line.contains(#"20Z""#))
        #expect(moments([line]) == ["prompt 0"])
    }
}
