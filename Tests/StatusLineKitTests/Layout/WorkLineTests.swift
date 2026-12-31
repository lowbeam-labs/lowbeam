import Foundation
import Testing

@testable import StatusLineKit

/// What is happening right now, who is at it, and when it will be done.
struct WorkLineTests {
    private static let now = Scenario.now.timeIntervalSince1970

    /// The parts of a line, without the space between its two sides.
    private func parts(
        _ line: KeyPath<StatusLayout, LineLayout>, json: String = #"{"session_id": "a"}"#, _ activity: Activity?
    ) throws -> [String] {
        let input = try #require(StatusInput(json: Data(json.utf8)))
        let layout = StatusLayout(input: input, activity: activity, now: Self.now, calendar: Scenario.calendar)
        return layout[keyPath: line].line(columns: 215).text
            .split(separator: /\ {3,}/).map(String.init)
    }

    @Test(
        "The line says what is going on, and for how long",
        arguments: zip(
            [
                .tool("Run the unit tests", others: 0, since: now - 72),
                .tool("editing a.swift", others: 2, since: now - 5),
                .thinking(since: now), .background("Build the app", others: 0, since: now - 700),
                .background("Build", others: 2, since: now - 59), .agents(since: now - 59), .scheduled(since: now - 5),
                .paused(.limit, since: now - 4000), .paused(.retry, since: now - 5), .question(since: now - 130),
                .waiting(since: now - 540),
                nil,
            ] as [CurrentWork?],
            [
                "Run the unit tests (1m 12s)", "editing a.swift and 2 more (5s)", "thinking (0s)",
                #"waiting for "Build the app" (11m)"#, #"waiting for "Build" and 2 more (59s)"#,
                "waiting for its agents (59s)", "waiting for the next round (5s)",
                "waiting for the limit to reset (1h 6m)", "waiting to try again (5s)",
                "waiting for your answer (2m 10s)",
                "waiting for you (since 7:51 AM)", "waiting for your first message",
            ]))
    func work(state: CurrentWork?, expected: String) throws {
        let named = #"{"session_id": "a", "session_name": "Rain cards"}"#
        #expect(try parts(\.work, json: named, Activity(work: state)).first == "💬 Rain cards – " + expected)
        #expect(try parts(\.work, Activity(work: state)).first == "💬 " + expected)
    }

    @Test("Without a session, nobody claims to know what is going on")
    func noSession() throws {
        #expect(try parts(\.work, json: #"{"session_name": "Rain cards"}"#, nil) == ["💬 Rain cards"])
        #expect(try parts(\.work, json: "{}", nil).isEmpty)
        #expect(try parts(\.arrival, json: "{}", nil).isEmpty)
        #expect(try parts(\.everywhere, json: "{}", nil).isEmpty)
        #expect(try parts(\.used, json: "{}", nil).isEmpty)
    }

    @Test(
        "Agents are counted by how they stand",
        arguments: zip(
            [
                Activity(), Activity(agentsRunning: 1, longestAgent: 5),
                Activity(agentsRunning: 24, agentsDone: 1230, agentsFailed: 4),
                Activity(agentsDone: 12), Activity(agentsFailed: 1),
                Activity(agentsRunning: 2, longestAgent: 4000, agentsDone: 3),
            ],
            [
                "👥 no agents yet", "👥 1 agent running for 5s", "👥 24 agents running, 4 failed, 1,230 done",
                "👥 agents: 12 done",
                "👥 agents: 1 failed", "👥 2 agents running, longest 1h 6m, 3 done",
            ]))
    func agents(activity: Activity, expected: String) throws {
        #expect(try parts(\.work, activity).last == expected)
    }

    private static let findings = Plan(done: 7, total: 12, unit: "findings", began: 0, lastDone: 0, changes: 7)
    private static let files = Plan(done: 1234, total: 5678, unit: "", began: 0, lastDone: 0, changes: 7)
    private static let steps = Plan(done: 2, total: 5, unit: "steps", began: 0, lastDone: 0, changes: 2)

    private static let arrivals: [(arrival: Arrival?, label: String, text: String)] = [
        (
            .expected(in: 2700, .plan(findings, each: 540), .good), "🏁 Done by",
            "8:45 AM (in 45m) – 7 of 12 findings done, 9m each"
        ),
        (
            .expected(in: 400_000, .plan(files, each: 23), .good), "🏁 Done by",
            "Tue 11:07 PM (in 4d 15h) – 1,234 of 5,678 done, 157 an hour"
        ),
        (
            .expected(in: 1500, .similar(.request, 9, of: 12), .good), "🏁 Done by",
            "8:25 AM (in 25m) – 9 of 12 similar requests took no longer"
        ),
        (
            .expected(in: 30, .similar(.agent, 3, of: 4), .warning), "🏁 Done by",
            "8:01 AM (in 1m), slower than usual – 3 of 4 similar agents took no longer"
        ),
        (
            .expected(in: 2700, .plan(findings, each: 540), .warning), "🏁 Done by",
            "8:45 AM (in 45m), slower than usual – 7 of 12 findings done, 9m each"
        ),
        (
            .expected(in: 2700, .plan(findings, each: 540), .critical), "🏁 Done by",
            "8:45 AM (in 45m), much slower than usual – 7 of 12 findings done, 9m each"
        ),
        (
            .expected(in: 600, .similar(.command, 6, of: 8), .good), "🏁 Done by",
            "8:10 AM (in 10m) – 6 of 8 similar commands took no longer"
        ),
        (
            .expected(in: 1830, .guess(.enough), .critical), "🏁 Done by",
            "8:31 AM (in 30m), much slower than usual – a rough guess"
        ),
        (
            .expected(in: 180, .guess(.nothing), .warning), "🏁 Done by",
            "8:03 AM (in 3m) – a rough guess, as there is nothing to compare with yet"
        ),
        (
            .expected(in: 180, .guess(.little), .warning), "🏁 Done by",
            "8:03 AM (in 3m) – a rough guess, as there is little to compare with yet"
        ),
        (
            .expected(in: 180, .guess(.enough), .warning), "🏁 Done by",
            "8:03 AM (in 3m), slower than usual – a rough guess"
        ),
        (.over(.completed, at: now - 540, took: 1690), "✅ Completed", "7:51 AM (9m ago) – took 28m"),
        (.over(.completed, at: now - 90_000, took: nil), "✅ Completed", "Thu 7:00 AM (1d 1h ago)"),
        (
            .over(.completed, at: now - 540, took: 17_340, paused: 15_600), "✅ Completed",
            "7:51 AM (9m ago) – took 4h 49m, 4h 20m of it paused"
        ),
        (
            .over(.completed, at: now - 540, took: 600, paused: 60), "✅ Completed",
            "7:51 AM (9m ago) – took 10m, 1m of it paused"
        ),
        // A tenth of it, or less than a minute, says nothing.
        (.over(.completed, at: now - 540, took: 601, paused: 60), "✅ Completed", "7:51 AM (9m ago) – took 10m"),
        (.over(.stopped, at: now - 540, took: 90, paused: 59), "❌ Stopped", "7:51 AM (9m ago) – after 1m 30s"),
        (
            .over(.completed, at: now - 540, took: 1690, unfinished: steps), "🟡 Paused",
            "7:51 AM (9m ago) – 2 of 5 steps done, after 28m"
        ),
        (.over(.interrupted, at: now - 5, took: 61), "✋ Interrupted", "7:59 AM (5s ago) – after 1m 1s"),
        (
            .over(.interrupted, at: now - 5, took: 61, unfinished: steps), "✋ Interrupted",
            "7:59 AM (5s ago) – after 1m 1s"
        ),
        (.over(.stopped, at: now - 540, took: 1690), "❌ Stopped", "7:51 AM (9m ago) – after 28m"),
        (
            .over(.completed, at: now - 540, took: 5, beside: ["Start the server"]), "✅ Completed",
            "7:51 AM (9m ago) – took 5s, still running: Start the server"
        ),
        (
            .over(.completed, at: now - 540, took: nil, beside: ["Start the server", "Watch", "Log"]), "✅ Completed",
            "7:51 AM (9m ago), still running: Start the server and 2 more"
        ),
        (.answer, "🏁 Done by", "depends on your answer"),
        (.round(.init(time: now + 260, delay: 0)), "🔁 Next round", "8:04 AM (in 4m)"),
        (.round(.init(time: now + 5, delay: 300)), "🔁 Next round", "8:00 AM (in 1m) – can begin up to 5m later"),
        (.round(.init(time: now, delay: 59)), "🔁 Next round", "8:00 AM (due now)"),
        (.round(nil), "🏁 Done by", "depends on the next round"),
        (.pause(until: now + 5400), "🟡 Paused until", "9:30 AM (in 1h 30m) – then it goes on by itself"),
        (.pause(until: now + 90_000), "🟡 Paused until", "Sat 9:00 AM (in 1d 1h) – then it goes on by itself"),
        (.pause(until: now + 5), "🟡 Paused until", "8:00 AM (in 1m) – then it goes on by itself"),
        (.pause(until: now), "🟡 Paused until", "8:00 AM (due now) – then it goes on by itself"),
        (.pause(until: nil), "🟡 Paused until", "the limit resets – then it goes on by itself"),
        (.news, "🏁 Done by", "depends on the next news from there"), (nil, "🏁 Done by", "nothing to do yet"),
    ]

    @Test(
        "There is always a time as long as anybody can know one, and always what it is based on",
        arguments: arrivals.indices)
    func arrival(index: Int) throws {
        let (arrival, label, text) = Self.arrivals[index]
        let line = try parts(\.arrival, Activity(arrival: arrival)).joined(separator: "   ")
        #expect(line.hasPrefix(label + " "))
        #expect(line.dropFirst(label.count).drop { $0 == " " } == text)
    }

    @Test("What an error has stopped says which error it was, as long as that is known")
    func stopped() throws {
        let trouble = Trouble(error: "rate_limit", time: Self.now - 60)
        let activity = Activity(arrival: .over(.stopped, at: Self.now - 60, took: 1690), trouble: trouble)
        #expect(try parts(\.arrival, activity).last == "7:59 AM (1m ago) – limit reached, after 28m")
    }

    @Test("Where there is little room, what is still running is said before how long the rest took")
    func narrowOver() throws {
        let input = try #require(StatusInput(json: Data(#"{"session_id": "a"}"#.utf8)))
        let arrival = Arrival.over(
            .completed, at: Self.now - 540, took: 1690, beside: ["Start the forecast server now"])
        let layout = StatusLayout(
            input: input, activity: Activity(arrival: arrival), now: Self.now, calendar: Scenario.calendar)
        let text = { (columns: Int) in layout.arrival.line(columns: columns).text }
        #expect(text(90) == "✅ Completed    7:51 AM (9m ago) – took 28m, still running: Start the forecast server now")
        #expect(text(76) == "✅ Completed    7:51 AM (9m ago), still running: Start the forecast server…")
        #expect(text(56) == "✅ Completed    7:51 AM (9m ago), still running: Start…")
    }

    @Test("Where there is little room, what it goes by leaves before the words for what the color says")
    func narrowArrival() throws {
        let input = try #require(
            StatusInput(json: Data(#"{"session_id": "a", "cost": {"total_duration_ms": 6e4}}"#.utf8)))
        let arrival = Arrival.expected(in: 2700, .plan(Self.findings, each: 540), .critical)
        let layout = StatusLayout(
            input: input, activity: Activity(arrival: arrival), now: Self.now, calendar: Scenario.calendar)
        let text = { (columns: Int) in layout.arrival.line(columns: columns).text }
        #expect(text(140).contains("usual – 7 of 12 findings done, 9m each   "))
        #expect(text(120).contains("usual – 7 of 12 findings done   "))
        #expect(text(120).hasSuffix("🕐 1m in this session"))
        #expect(text(84) == "🏁 Done by      8:45 AM (in 45m), much slower than usual – 7 of 12 findings done")
        #expect(text(76) == "🏁 Done by      8:45 AM (in 45m), much slower than usual")
        #expect(text(56) == "🏁 Done by      8:45 AM (in 45m), much slower than usual")
        #expect(text(50) == "🏁 Done by      8:45 AM (in 45m)")
    }

    /// The tones of the words in a line but for the quiet ones.
    private func tones(_ arrival: Arrival?) throws -> [Tone] {
        let input = try #require(StatusInput(json: Data(#"{"session_id": "a"}"#.utf8)))
        let layout = StatusLayout(
            input: input, activity: Activity(arrival: arrival), now: Self.now, calendar: Scenario.calendar)
        return layout.arrival.left.flatMap(\.runs).filter { !$0.isIcon }.map(\.tone).filter { $0 != .quiet }
    }

    @Test("The time has the color of how it stands, and what is over says so in green, yellow or red")
    func arrivalColors() throws {
        for level in Level.allCases {
            for basis in [.guess(.nothing), .guess(.little)] as [Arrival.Basis] {
                #expect(try tones(.expected(in: 60, basis, level)) == [.label, .state(level)])
            }
            let late = level == .good ? [] : [Tone.state(level)]
            for basis in [.similar(.request, 3, of: 3), .plan(Self.steps, each: 9), .guess(.enough)] as [Arrival.Basis]
            {
                #expect(try tones(.expected(in: 60, basis, level)) == [.label, .state(level)] + late)
            }
        }
        #expect(
            try tones(.over(.completed, at: 0, took: 9, unfinished: Self.steps)) == [
                .verdict(.warning), .state(.warning),
            ])
        #expect(try tones(.over(.completed, at: 0, took: 9)) == [.verdict(.good), .state(.good)])
        #expect(try tones(.over(.interrupted, at: 0, took: 9)) == [.verdict(.warning), .state(.warning)])
        #expect(try tones(.over(.stopped, at: 0, took: 9)) == [.verdict(.critical), .state(.critical)])
        #expect(
            try tones(.over(.completed, at: 0, took: 9, beside: ["x"])) == [.verdict(.good), .state(.good), .primary])
        #expect(try tones(.round(.init(time: 0, delay: 0))) == [.label, .state(.good)])
        #expect(try tones(.pause(until: 0)) == [.verdict(.warning), .state(.warning)])
        #expect(try tones(.pause(until: nil)) == [.verdict(.warning)])
        #expect(try tones(.answer) == [.label, .state(.warning)])
        for arrival in [Arrival.news, .round(nil), nil] { #expect(try tones(arrival) == [.label]) }
    }

    @Test("Of a session that is not saved, only the hooks and Claude Code itself can tell")
    func notSaved() throws {
        let named = #"{"session_id": "a", "session_name": "Rain cards"}"#
        let activity = Activity(agentsRunning: 1, isSaved: false, totals: ConversationTotals())
        #expect(try parts(\.work, json: named, activity) == ["💬 Rain cards", "👥 1 agent running"])
        #expect(try parts(\.arrival, activity) == ["🏁 Done by", "not known, as this session is not saved"])
        #expect(try parts(\.used, activity) == ["🧰 Skills used  not known, as this session is not saved"])
        let window = #"{"context_window": {"used_percentage": 58}}"#
        #expect(try parts(\.context, json: window, activity) == ["📊 Context", "[█████░░░░░] 58%"])
    }

    @Test("Beside it stands how long the session went on and how much was written in it, or in what time")
    func soFar() throws {
        let right = { (lines: String, restart: Double?) in
            let json = #"{"session_id": "a", "cost": {"total_duration_ms": 26640000\#(lines)}}"#
            var activity = Activity()
            activity.counted = restart.map { .since($0) } ?? .session
            return try parts(\.arrival, json: json, activity).last
        }
        let lines = #", "total_lines_added": 12345, "total_lines_removed": 1"#
        let none = #", "total_lines_added": 0, "total_lines_removed": 0"#
        #expect(try right("", nil) == "🕐 7h 24m in this session")
        #expect(try right(none, nil) == "🕐 7h 24m in this session")
        #expect(try right(lines, nil) == "🕐 7h 24m in this session, +12,345 −1 lines written")
        #expect(try right(lines, Self.now - 26_686) == "🕐 7h 24m since 12:35 AM, +12,345 −1 lines written")
        // It was closed for a while in between.
        #expect(try right(lines, Self.now - 200_000) == "🕐 open 7h 24m since last Wed, +12,345 −1 lines written")
    }

    @Test("Where something is missing, the numbers of Claude Code are no more than the least that it was")
    func leastNumbers() throws {
        let json = #"{"session_id": "a", "cost": {"total_cost_usd": 4, "total_duration_ms": 26640000}}"#
        var activity = Activity()
        activity.counted = .incomplete
        #expect(try parts(\.arrival, json: json, activity).last == "🕐 at least 7h 24m in this session")
        #expect(try parts(\.cost, json: json, activity).last == "at least $4.00 this session")
    }

    @Test("Where there is little room, the lines leave before the words for the time that they were written in")
    func narrowSoFar() throws {
        let right = { (scenario: String, columns: Int) in
            try Scenario.named(scenario).lines(columns: columns).map(\.text)
                .compactMap { line in line.firstIndex(of: "🕐").map { String(line[$0...]) } }
        }
        #expect(try right("After a new login", 200) == ["🕐 5h 36m since 2:24 AM, +12,345 −678 lines written"])
        #expect(try right("After a new login", 160) == ["🕐 5h 36m since 2:24 AM"])
        #expect(try right("After a new login", 90) == ["🕐 5h 36m since 2:24 AM"])
        #expect(try right("Resumed after a login", 190) == ["🕐 open 47m since 8:53 PM, +5,230 −1,940 lines written"])
        #expect(try right("Resumed after a login", 160) == ["🕐 open 47m since 8:53 PM"])
        #expect(try right("Goes on after a crash", 110) == ["🕐 at least 47m in this session"])
        #expect(try right("Goes on after a crash", 100) == ["🕐 at least 47m open"])
        let json = #"{"session_id": "a", "cost": {"total_duration_ms": 26640000}}"#
        // At last nothing but this is left. A time alone would look like what is left until Claude is done.
        for (period, expected) in [
            (CountPeriod.session, "🕐 7h 24m open"), (.since(Self.now - 26_686), "🕐 7h 24m open"),
            (.since(Self.now - 200_000), "🕐 open 7h 24m"), (.incomplete, "🕐 at least 7h 24m"),
        ] {
            var activity = Activity()
            activity.counted = period
            let layout = StatusLayout(
                input: try #require(StatusInput(json: Data(json.utf8))), activity: activity, now: Self.now,
                calendar: Scenario.calendar)
            #expect(layout.arrival.line(columns: 76).text.hasSuffix("   " + expected))
        }
    }
}
