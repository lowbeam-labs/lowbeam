import Foundation
import Testing

@testable import StatusLineKit

/// What the context, the cache, the API, the tools and all sessions together say.
struct ConsumptionTests {
    private static let now = Scenario.now.timeIntervalSince1970

    private func parts(
        _ line: KeyPath<StatusLayout, LineLayout>, _ fields: String = "", _ activity: Activity = Activity()
    ) throws -> [String] {
        let input = try #require(StatusInput(json: Data(#"{"session_id": "a"\#(fields)}"#.utf8)))
        let layout = StatusLayout(
            input: input, activity: activity, prices: Scenario.prices, now: Self.now, calendar: Scenario.calendar)
        return layout[keyPath: line].line(columns: 215).text
            .split(separator: /\ {3,}/).map(String.init)
    }

    /// The line of an account that has told of no limits.
    private func limitLine(_ activity: Activity) throws -> [String] {
        let input = try #require(StatusInput(json: Data(#"{"session_id": "a"}"#.utf8)))
        let layout = StatusLayout(input: input, activity: activity, now: Self.now, calendar: Scenario.calendar)
        return try #require(layout.usageLimits.first).line(columns: 215).text
            .split(separator: /\ {3,}/).map(String.init)
    }

    // MARK: Context

    private static let window =
        #", "context_window": {"used_percentage": 58, "total_input_tokens": 580000, "context_window_size": 1000000}"#

    @Test("The context says how fast it grows and when it will be full, once that is known")
    func growth() throws {
        let line = try parts(\.context, Self.window, Activity(contextGrowth: 50))
        let room = "[█████░░░░░] 59% – 387K of 967K left until auto-compact (1M max)"
        #expect(line.last == room + ", +3K/min, full in 2h 9m")
        #expect(try parts(\.context, Self.window).last == room)
        // Too little to be shown in thousands.
        #expect(try parts(\.context, Self.window, Activity(contextGrowth: 8)).last?.contains("/min") == false)
    }

    @Test(
        "The session says how often it was compacted, as soon as somebody has counted",
        arguments: zip(
            [0, 1, 2, 7], ["not compacted yet", "compacted once", "compacted 2 times", "compacted 7 times"]))
    func compactions(count: Int, expected: String) throws {
        let activity = Activity(totals: ConversationTotals(compactions: count))
        #expect(try parts(\.context, Self.window, activity).last?.hasSuffix(" (1M max), " + expected) == true)
    }

    @Test(
        "Right after a compaction, it says which one that was",
        arguments: zip([nil, 0, 1, 2, 11], ["", "", "", " for the 2nd time", " for the 11th time"]))
    func justCompacted(count: Int?, expected: String) throws {
        let activity = Activity(totals: count.map { ConversationTotals(compactions: $0) })
        let fields = #", "context_window": {"total_input_tokens": 0}, "prompt_cache": {}"#
        #expect(
            try parts(\.context, fields, activity) == [
                "📊 Context", "compacted\(expected), its size follows with the next answer",
            ])
    }

    @Test(
        "The cache says how much came from it and what that has saved, or that it is cold",
        arguments: zip(
            [
                #""warm": true, "hit_ratio": 0.94, "cache_write_tokens": 890000, "ttl": "1h""#,
                #""warm": true, "hit_ratio": 0.5, "cache_write_tokens": 890000, "ttl": "1h""#,
                #""warm": true, "hit_ratio": 1, "cache_write_tokens": 890000"#, #""warm": true, "hit_ratio": 0.999"#,
                #""warm": true, "hit_ratio": 0.6, "cache_write_tokens": 2000, "ttl": "5m""#,
                #""warm": false, "hit_ratio": 0.94"#,
            ],
            [
                "💾 94% cache hits, $49.42 saved, 13.9M read, 890K written", "💾 50% cache hits, 890K read, 890K written",
                "💾 100% cache hits", "💾 99% cache hits", "💾 60% cache hits, 3K read, 2K written",
                "🧊 cache cold, the next message costs more",
            ]))
    func cache(fields: String, expected: String) throws {
        let json = #", "model": {"id": "claude-opus-5-6"}, "prompt_cache": {"caching_observed": true, \#(fields)}"#
        #expect(try parts(\.context, json).last == expected)
    }

    @Test("Every process counts the use of the cache for itself, so after a resume it says since when")
    func resumedCache() throws {
        var activity = Activity()
        activity.cacheCountedSince = Self.now - 8 * 86_400
        let line = { (cache: String) in
            let json =
                #", "model": {"id": "claude-opus-5-6"}, "prompt_cache": {"caching_observed": true, "warm": true, \#(cache)}"#
            return try parts(\.context, json, activity).last
        }
        #expect(
            try line(#""hit_ratio": 0.94, "cache_write_tokens": 890000, "ttl": "1h""#)
                == "💾 94% cache hits, $49.42 saved since Jan 7")
        #expect(try line(#""hit_ratio": 1"#) == "💾 100% cache hits since Jan 7")
    }

    // MARK: The API

    @Test(
        "Where nobody tells of limits, the API is fine as long as it answers, and an old answer is no problem",
        arguments: zip(
            [nil, 60, 1799, 1801, 90_000],
            [
                "⚪ no answer yet", "🟢 API ok, answered 7:59 AM", "🟢 API ok, answered 7:30 AM", "⚪ answered 30m ago",
                "⚪ answered 1d 1h ago",
            ]))
    func health(age: Double?, expected: String) throws {
        #expect(
            try limitLine(Activity(lastAnswer: age.map { Self.now - $0 })) == [
                "⏳ Limits", "none reported – see /usage", expected,
            ])
    }

    @Test("Nobody says that the API is fine while an answer keeps Claude waiting for far longer than usual")
    func silence() throws {
        let state = { (work: CurrentWork, latency: Double?, lastAnswer: Double) in
            var activity = Activity(latency: latency, lastAnswer: Self.now - lastAnswer)
            activity.work = work
            return try limitLine(activity).last?.split(separator: ",").first
        }
        let waiting = CurrentWork.thinking(since: Self.now - 1200)
        for latency in [14.0, nil] { #expect(try state(waiting, latency, 1300) == "⚪ no answer for 20m") }
        #expect(try state(waiting, 400, 1300) == "🟢 API ok")
        // The first part of the answer was there a minute ago.
        #expect(try state(waiting, 14, 60) == "🟢 API ok")
        #expect(try state(.thinking(since: Self.now - 120), 14, 1300) == "🟢 API ok")
        #expect(try state(.tool("Run the tests", others: 0, since: Self.now - 1200), 14, 1300) == "🟢 API ok")
    }

    @Test("How long an answer takes stands behind the state of the API, as long as that is fine")
    func latency() throws {
        var activity = Activity(latency: 14.4, lastAnswer: Self.now - 60)
        #expect(try limitLine(activity).last == "🟢 API ok, answered 7:59 AM, 14s per answer")
        #expect(try sides(activity, [.sevenDay]) == ["🟢 API ok, limits updated 7:58 AM, 14s per answer"])
        #expect(
            try sides(activity, [.fiveHour, .sevenDay]) == ["🟢 API ok, 14s per answer", "🔄 limits updated 7:58 AM"])
        activity.trouble = Trouble(error: "server_error", time: Self.now)
        #expect(try limitLine(activity).last == "🔴 API error at 8:00 AM, answered 7:59 AM")
        activity = Activity(latency: 14.4, lastAnswer: Self.now - 9000)
        #expect(try limitLine(activity).last == "⚪ answered 2h 30m ago")
    }

    /// The last hour of a limit that was confirmed two minutes ago.
    private func reading(_ percentage: Double) -> LimitReadings.Reading {
        var trend = LimitTrend(resetsAt: Self.now + 7800, percentage: percentage, heardAt: nil)
        trend.confirmedAt = Self.now - 120
        return .open(.init(percentage: percentage, resetsAt: Self.now + 7800), trend)
    }

    /// What stands on the right of each limit.
    private func sides(_ activity: Activity, _ kinds: [LimitKind]) throws -> [String] {
        let input = try #require(StatusInput(json: Data(#"{"session_id": "a"}"#.utf8)))
        let known = Dictionary(uniqueKeysWithValues: kinds.map { ($0, reading(40)) })
        let layout = StatusLayout(
            input: input, activity: activity, now: Self.now, calendar: Scenario.calendar, limits: .init(known: known))
        return layout.usageLimits.map { LineLayout(left: $0.right).line(columns: 200).text }
    }

    @Test("With one limit, how old the data is stands behind the state of the API, and with more of them below it")
    func ages() throws {
        let fine = Activity(lastAnswer: Self.now - 9000)
        #expect(try sides(fine, [.sevenDay]) == ["🟢 API ok, limits updated 7:58 AM"])
        #expect(try sides(fine, [.fiveHour, .sevenDay]) == ["🟢 API ok", "🔄 limits updated 7:58 AM"])
        #expect(try sides(fine, LimitKind.allCases) == ["🟢 API ok", "🔄 limits updated 7:58 AM", ""])
        let failed = Activity(trouble: Trouble(error: "server_error", time: Self.now - 60))
        #expect(try sides(failed, [.fiveHour]) == ["🔴 API error at 7:59 AM, limits updated 7:58 AM"])
        #expect(
            try sides(failed, [.fiveHour, .sevenDay]) == ["🔴 API error at 7:59 AM", "🔄 limits updated 7:58 AM"])
        // In a narrow window it goes without saying what is meant.
        for (columns, warning) in [(140, "🟡 limits updated 2h 30m ago"), (80, "🟡 updated 2h 30m ago")] {
            let lines = try Scenario.named("Old usage data").lines(columns: columns)
            #expect(lines.contains { $0.text.hasSuffix(warning) })
        }
    }

    @Test(
        "An error of the API is said in plain words",
        arguments: zip(
            ["cloud_credential_error", "server_error", "unknown"], ["not signed in", "API error", "request failed"]))
    func trouble(error: String, expected: String) throws {
        let activity = Activity(lastAnswer: Self.now - 3600, trouble: Trouble(error: error, time: Self.now - 60))
        #expect(try limitLine(activity).last == "🔴 \(expected) at 7:59 AM, answered 7:00 AM")
        let first = Activity(trouble: Trouble(error: error, time: Self.now - 60))
        #expect(try limitLine(first).last == "🔴 \(expected) at 7:59 AM")
    }

    // MARK: Sessions

    @Test("Beside the cost stands what goes through the models, here and in all sessions")
    func consumption() throws {
        var activity = Activity(tokensPerMinute: 820_000, dollarsPerHour: 21.3)
        activity.everywhere = .init(
            sessions: 3, working: 2, agentsRunning: 24, tokensPerMinute: 18_600_000, dollarsPerHour: 164.2)
        let cost = #", "cost": {"total_cost_usd": 3}"#
        #expect(
            try parts(\.cost, cost, activity) == [
                "💰 Cost", "$3.00 this session", "⚡ This session: 820K tokens/min, $21.30 an hour",
            ])
        #expect(
            try parts(\.everywhere, "", activity) == [
                "🌐 All sessions 3 open, 2 at work, 24 agents running",
                "⚡ All sessions: 18.6M tokens/min, $164.20 an hour",
            ])
        #expect(try parts(\.cost, cost, Activity(tokensPerMinute: 0)).last == "⚡ This session: 0 tokens/min")
        #expect(try parts(\.cost, cost).count == 2)
    }

    @Test("Other sessions are only spoken of when there are any")
    func onlyThisSession() throws {
        #expect(try parts(\.everywhere) == ["🌐 All sessions only this one is open"])
        var activity = Activity()
        activity.everywhere = .init(sessions: 2, working: 0, agentsRunning: 1)
        #expect(
            try parts(\.everywhere, "", activity) == [
                "🌐 All sessions 2 open, 0 at work, 1 agent running", "⚡ All sessions: 0 tokens/min",
            ])
    }

    @Test("Where there is little room, it is still said whose consumption it is, in fewer words")
    func narrowConsumption() throws {
        let right = { (columns: Int) in
            let lines = try Scenario.named("Full data, on pace").lines(columns: columns).map {
                $0.text
            }
            return lines.compactMap { line in line.firstIndex(of: "⚡").map { String(line[$0...]) } }
        }
        #expect(try right(104) == ["⚡ Session: 820K/min", "⚡ All: 18.6M/min"])
        // The totals need this room even more.
        #expect(try right(80) == ["⚡ All: 18.6M/min"])
        #expect(try right(120) == ["⚡ This session: 820K tokens/min", "⚡ All sessions: 18.6M tokens/min"])
        #expect(
            try right(244) == [
                "⚡ This session: 820K tokens/min, $21.30 an hour", "⚡ All sessions: 18.6M tokens/min, $164.20 an hour",
            ])
    }

    @Test("The skills that were used most come first")
    func skills() throws {
        let used = { (skills: [String: Int]) in
            try parts(\.used, "", Activity(totals: ConversationTotals(skills: skills)))
        }
        #expect(try used([:]) == ["🧰 Skills used  none yet", "🔧 no commands yet"])
        #expect(try parts(\.used) == ["🧰 Skills used  counting…"])
        #expect(try used(["b": 1, "a": 1, "c": 5]).first == "🧰 Skills used  c, a, b")
        #expect(
            try used(["a": 1, "b": 1, "c": 1, "d": 1, "e": 1, "f": 1, "g": 1]).first
                == "🧰 Skills used  a, b, c, d, e and 2 more")
    }

    @Test("Tools are counted by what they are for")
    func tools() throws {
        let totals = ConversationTotals(
            tools: ["Bash": 1411, "Edit": 30, "Write": 7, "MultiEdit": 1, "WebFetch": 1, "Read": 90])
        #expect(
            try parts(\.used, "", Activity(totals: totals)).last
                == "🔧 1,411 commands, 38 edits, 1 web lookup in this session")
        let one = ConversationTotals(tools: ["Edit": 1])
        #expect(try parts(\.used, "", Activity(totals: one)).last == "🔧 1 edit in this session")
    }

    @Test(
        "The tools are those of the conversation, and say since when if the numbers around them do not go back so far")
    func ownersOfTools() throws {
        var activity = Activity(totals: ConversationTotals(tools: ["Bash": 123_456, "Edit": 4321]))
        activity.began = Self.now - 73 * 86_400
        let tools = { try parts(\.used, "", activity).last }
        #expect(try tools() == "🔧 123,456 commands, 4,321 edits in this session")
        activity.counted = .since(Self.now - 20_000)
        #expect(try tools() == "🔧 123,456 commands, 4,321 edits since Nov 3")
        // What agents have used is not among them, whether they are still at work or not.
        for change in [
            { $0.agentsRunning = 1 }, { $0.agentsDone = 1 }, { $0.agentsFailed = 1 },
        ] as [(inout Activity) -> Void] {
            var team = activity
            change(&team)
            #expect(
                try parts(\.used, "", team).last == "🔧 123,456 commands, 4,321 edits since Nov 3, without agents")
        }
    }

    @Test("Where there is little room, the period leaves before the edits, unless other numbers have another one")
    func narrowTools() throws {
        let right = { (name: String, columns: Int) in
            try Scenario.named(name).lines(columns: columns).map(\.text)
                .compactMap { line in line.firstIndex(of: "🔧").map { String(line[$0...]) } }.first
        }
        let usual = "Full data, on pace"
        #expect(try right("Quiet session", 244) == "🔧 no commands yet")
        #expect(try right(usual, 244) == "🔧 412 commands, 38 edits in this session, without agents")
        #expect(try right(usual, 164) == "🔧 412 commands, 38 edits in this session")
        #expect(try right(usual, 120) == "🔧 412 commands, 38 edits")
        #expect(try right(usual, 80) == "🔧 412 commands")
        let login = "After a new login"
        #expect(try right(login, 244) == "🔧 123,456 commands, 4,321 edits since Nov 3, without agents")
        #expect(try right(login, 164) == "🔧 123,456 commands, 4,321 edits since Nov 3")
        #expect(try right(login, 120) == "🔧 123,456 commands since Nov 3")
        #expect(try right(login, 80) == "🔧 123,456 commands")
        // Where there are only edits, they are what matters most.
        var scenario = try Scenario.named(login)
        scenario.activity.totals?.tools = ["Edit": 4321]
        #expect(scenario.lines(columns: 80).contains { $0.text.hasSuffix("   🔧 4,321 edits") })
    }
}
