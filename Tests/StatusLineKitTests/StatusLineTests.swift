import Foundation
import Testing

@testable import StatusLineKit

struct StatusLineTests {
    @Test(
        "A refresh remembers the effort level the session is set to, when it knows both",
        arguments: zip(
            [
                #"{"session_id": "a", "effort": {"level": "high"}}"#, #"{"session_id": "a"}"#,
                #"{"effort": {"level": "high"}}"#, "{",
            ], [["high of a"], [], [], []]))
    func effort(json: String, expected: [String]) {
        var remembered: [String] = []
        let statusLine = StatusLine(
            environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil }, spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil },
            rememberEffort: { remembered.append("\($0) of \($1)") })
        _ = statusLine.lines(for: Data(json.utf8))
        #expect(remembered == expected)
    }

    @Test(
        "The line says what the session is about, and its name as long as that is not known",
        arguments: zip(["a", "b"], ["💬 Rain map", "💬 Hello"]))
    func topic(session: String, expected: String) {
        let statusLine = StatusLine(
            environment: ["NO_COLOR": "1"], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil }, spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil },
            subject: { $0.session == "a" ? Subject(topic: "Rain map") : nil })
        // Also when the session is resumed, and after a compaction, when nothing is said to be in the context.
        for context in ["{}", #"{"total_input_tokens": 0}"#, #"{"total_input_tokens": 9}"#] {
            let json = #"{"session_id": "\#(session)", "session_name": "Hello", "context_window": \#(context)}"#
            #expect(statusLine.render(Data(json.utf8)).contains(expected))
        }
    }

    @Test(
        "Nobody looks for a topic before there is an answer",
        arguments: zip(
            [#""prompt_cache": null"#, #""prompt_cache": {}"#, #""context_window": {"total_input_tokens": 9}"#],
            [nil, "/talk.jsonl", "/talk.jsonl"]))
    func conversation(field: String, expected: String?) {
        var transcripts: [String?] = []
        let statusLine = StatusLine(
            environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil }, spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil },
            subject: {
                transcripts.append($0.transcript)
                return nil
            })
        _ = statusLine.lines(for: Data(#"{"session_id": "a", "transcript_path": "/talk.jsonl", \#(field)}"#.utf8))
        #expect(transcripts == [expected])
    }

    @Test(
        "A session has gone on since Claude Code has said how long it lasts, for hours if the Mac fell asleep then",
        arguments: zip([nil, 0, 2, 3600, -60], [5.0, 5, 7, 3605, 5]))
    func duration(age: Double?, expected: Double) {
        var durations: [Double] = []
        let statusLine = StatusLine(
            environment: [:], asked: age.map { Scenario.now - $0 }, now: Scenario.now, calendar: Scenario.calendar,
            workingDirectory: "/here", git: { _, _ in nil },
            spending: {
                durations.append($0.duration)
                return CostLedger.Totals()
            }, nextStep: { _ in nil })
        let cost = #"{"total_cost_usd": 3, "total_duration_ms": 5000}"#
        _ = statusLine.lines(for: Data(#"{"session_id": "a", "cost": \#(cost)}"#.utf8))
        #expect(durations == [expected])
    }

    @Test(
        "A cost also counts for the account of the session, unless that is a plan whose limits are known",
        arguments: [(nil, "key"), (false, "key"), (true, nil)] as [(Bool?, String?)])
    func account(isOnPlan: Bool?, expected: String?) {
        var accounts: [String?] = []
        let statusLine = StatusLine(
            environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil },
            spending: {
                accounts.append($0.account)
                return .init(month: 7, account: $0.account.map { _ in .init(cost: 3) })
            },
            account: {
                #expect($0.session == "a")
                return "key"
            }, nextStep: { _ in nil }, limits: { _ in .init(isOnPlan: isOnPlan) })
        let cost = #"{"total_cost_usd": 3, "total_duration_ms": 5000}"#
        let lines = statusLine.lines(for: Data(#"{"session_id": "a", "cost": \#(cost)}"#.utf8)).map(\.text)
        #expect(accounts == [expected])
        #expect(lines.contains { $0.hasPrefix("⏳ Usage        $3.00 this month") } == (expected != nil))
    }

    @Test("Whoever adds the costs up hears what a cost covers, if anybody knows that")
    func spending() {
        for period in [nil, CountPeriod.since(5), .incomplete] {
            var looks: [CostLedger.Look] = []
            let statusLine = StatusLine(
                environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
                git: { _, _ in nil },
                spending: {
                    looks.append($0)
                    return CostLedger.Totals()
                }, nextStep: { _ in nil },
                activity: { _, _ in
                    period.map {
                        var activity = Activity()
                        activity.counted = $0
                        return activity
                    }
                })
            let cost = #"{"total_cost_usd": 3, "total_duration_ms": 5000}"#
            _ = statusLine.lines(for: Data(#"{"session_id": "a", "cost": \#(cost)}"#.utf8))
            #expect(looks.map(\.period) == [period ?? .session])
            #expect(looks.map(\.duration) == [5])
            #expect(looks.map(\.cost) == [3])
        }
    }

    @Test(
        "Every time in the lines goes by the clock of the user",
        arguments: ["Full data, on pace", "Goes on after a crash", "Waiting for you", "Paused with steps left"])
    func twentyFourHours(name: String) throws {
        let scenario = try Scenario.named(name)
        let lines = { (hasTwentyFourHours: Bool) in
            StatusLine(
                environment: ["NO_COLOR": "1", "COLUMNS": "240"], now: Scenario.now, calendar: Scenario.calendar,
                hasTwentyFourHours: hasTwentyFourHours, workingDirectory: "/here", git: { _, _ in nil },
                spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil }, limits: scenario.limits(of:),
                activity: { _, _ in scenario.activity }
            ).render(scenario.json)
        }
        let times = /\d{1,2}:\d\d/
        #expect(lines(false).contains(" AM") || lines(false).contains(" PM"))
        #expect(!lines(true).contains(/\d [AP]M/))
        #expect(lines(true).matches(of: times).count == lines(false).matches(of: times).count)
    }

    @Test("What is known of the limits counts, and not only what this session reports")
    func limits() {
        let statusLine = StatusLine(
            environment: ["NO_COLOR": "1"], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil }, spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil },
            limits: { input in
                #expect(input.limits[.sevenDay]?.percentage == 76)
                return LimitReadings(known: [.sevenDay: .open(.init(percentage: 88, resetsAt: 1_800_262_800), nil)])
            })
        let json = #"{"rate_limits": {"seven_day": {"used_percentage": 76, "resets_at": 1800262800}}}"#
        #expect(statusLine.render(Data(json.utf8)).contains("Weekly limit [████████░░] 88% – "))
    }

    @Test("What Claude has said about its goal is what the arrival goes by")
    func goal() {
        var goals: [Goal?] = []
        let goal = Goal(quote: "7 of 12", unit: "findings", messages: ["7 of 12"])
        let statusLine = StatusLine(
            environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil }, spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil },
            subject: { $0.session == "a" ? Subject(topic: "Review", goal: goal) : nil },
            activity: { _, goal in
                goals.append(goal)
                return nil
            })
        for session in ["a", "b"] { _ = statusLine.lines(for: Data(#"{"session_id": "\#(session)"}"#.utf8)) }
        #expect(goals == [goal, nil])
    }

    @Test(
        "What is on none of the lines is not looked up",
        arguments: [
            (nil, ["topic", "git", "details", "prices", "suggestion", "upgrade"]),
            ([.context, .limits, .cost, .sessions, .skills], ["prices"]), ([.project], ["git"]),
            ([.pullRequest], ["git", "details"]), ([.work], ["topic"]), ([.arrival], ["topic"]),
            ([.suggestion], ["suggestion"]), ([.upgrade], ["upgrade"]),
        ] as [([LineName]?, [String])])
    func hiddenLines(lines: [LineName]?, expected: [String]) {
        var lookups: [String] = []
        let statusLine = StatusLine(
            environment: [:], configuration: Configuration(arrangement: Arrangement(lines: lines)), now: Scenario.now,
            calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in
                lookups.append("git")
                return nil
            },
            spending: { _ in CostLedger.Totals() },
            nextStep: { _ in
                lookups.append("suggestion")
                return nil
            },
            upgrade: { _ in
                lookups.append("upgrade")
                return nil
            },
            subject: { _ in
                lookups.append("topic")
                return nil
            },
            pullRequestDetails: { _, _, _ in
                lookups.append("details")
                return nil
            },
            prices: {
                lookups.append("prices")
                return []
            })
        let cache = #""prompt_cache": {"caching_observed": true, "hit_ratio": 0.5}"#
        _ = statusLine.lines(for: Data(#"{"pr": {"number": 7}, \#(cache)}"#.utf8))
        #expect(lookups.sorted() == expected.sorted())
    }

    @Test("The folder that a session was started in says, too, whether it is compacted by itself")
    func autoCompact() {
        let statusLine = StatusLine(
            environment: ["NO_COLOR": "1", "COLUMNS": "200"], now: Scenario.now, calendar: Scenario.calendar,
            autoCompact: { AutoCompact(isOn: $0 != "/quiet") }, workingDirectory: "/here", git: { _, _ in nil },
            spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil })
        for (folder, isOn) in [("/quiet", false), ("/other", true)] {
            let window = #"{"used_percentage": 50, "total_input_tokens": 500000, "context_window_size": 1000000}"#
            let json = #"{"workspace": {"project_dir": "\#(folder)"}, "context_window": \#(window)}"#
            #expect(statusLine.render(Data(json.utf8)).contains("until auto-compact") == isOn)
        }
    }

    @Test("GitHub is only asked about a pull request and the last commit there, and prices only matter for a cache")
    func lookups() {
        var lookups: [String] = []
        var git: GitStatus?
        let statusLine = StatusLine(
            environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in git }, spending: { _ in CostLedger.Totals() }, nextStep: { _ in nil },
            pullRequestDetails: { pullRequest, directory, commit in
                lookups.append("details of \(pullRequest.number) in \(directory) at \(commit ?? "nothing known")")
                return nil
            },
            prices: {
                lookups.append("prices")
                return []
            })
        for json in [
            "{}", #"{"pr": {"number": 7}}"#, #"{"prompt_cache": {"caching_observed": true, "hit_ratio": 0.5}}"#,
            #"{"prompt_cache": {}}"#,
        ] {
            _ = statusLine.lines(for: Data(json.utf8))
        }
        #expect(lookups == ["details of 7 in /here at nothing known", "prices"])
        lookups = []
        // A commit that is only here is not there yet, and neither is one of a branch that is only here.
        for ahead in [0, 1, nil] {
            git = GitStatus(head: .branch("main"), commit: "c1", ahead: ahead)
            _ = statusLine.lines(for: Data(#"{"pr": {"number": 7}}"#.utf8))
        }
        #expect(lookups == ["c1", "nothing known", "nothing known"].map { "details of 7 in /here at " + $0 })
    }

    @Test("How a session is paid for is looked up before anything that somebody has to pay for begins")
    func order() {
        var lookups: [String] = []
        let statusLine = StatusLine(
            environment: [:], now: Scenario.now, calendar: Scenario.calendar, workingDirectory: "/here",
            git: { _, _ in nil }, spending: { _ in CostLedger.Totals() },
            nextStep: { _ in
                lookups.append("suggestion")
                return nil
            },
            upgrade: { _ in
                lookups.append("upgrade")
                return nil
            },
            subject: { _ in
                lookups.append("topic")
                return nil
            },
            limits: { _ in
                lookups.append("limits")
                return LimitReadings()
            })
        _ = statusLine.lines(for: Data(#"{"session_id": "a"}"#.utf8))
        #expect(lookups.first == "limits" && lookups.count == 4)
    }

    @Test("The colors go with the theme of Claude Code")
    func theme() {
        for (theme, color) in [("light", "38;2;36;41;47"), ("dark", "38;2;232;230;227"), ("auto", "39"), (nil, "39")] {
            let statusLine = StatusLine(
                environment: ["COLORTERM": "truecolor"], theme: theme, now: Scenario.now, calendar: Scenario.calendar,
                workingDirectory: "/work", git: { _, _ in nil }, spending: { _ in CostLedger.Totals() },
                nextStep: { _ in nil })
            #expect(statusLine.render(Data("{}".utf8)).hasPrefix("\u{1B}[1;\(color)m📁 work"))
        }
    }

    @Test("Choices that cannot be read are said, because that turns a lot off")
    func damagedConfiguration() {
        let text = StatusLine.text(for: "{}", configuration: Configuration(json: Data("{,".utf8)))
        #expect(
            text.last == "🔧 Your choices config.json is not valid JSON, so nothing in it counts, and /lowbeam helps")
        #expect(StatusLine.text(for: "{}").allSatisfy { !$0.contains("🔧") })
    }
}
