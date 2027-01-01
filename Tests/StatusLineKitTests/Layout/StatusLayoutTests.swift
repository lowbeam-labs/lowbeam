import Foundation
import Testing

@testable import StatusLineKit

struct StatusLayoutTests {
    // MARK: Fitting

    /// In 360 columns even the longest scenario has all the room it wants.
    private static let widths = 1...360

    @Test(
        "A line that is too long gives up the least important part first",
        arguments: zip(
            [
                "Worktree and agent", "Cold cache", "Compacts at 400K", "Full data, on pace", "Over pace",
                "Full data, on pace", "Full data, on pace", "Full data, on pace",
            ],
            [
                ["🌿", "1 staged", "🌳", "🤖", "+1 line"],
                ["59%", "[█", "387K of 967K", "compacted 7", "+3K/min", "(1M max)", "until auto-compact"],
                ["63%", "[█", "135K of 367K", "compacted 7", "+3K/min", "(1M max)", "until auto-compact"],
                ["48%", "limit [", "on track for", "resets in", "based on", "10:10 AM"],
                ["62%", "limit [", "resets in", "based on", "10:10 AM"],
                ["$12.85", "$31.40", "$310.20"],
                ["8:45 AM", "7 of 12 screens"],
                ["🌐", "24 agents running", "2 at work"],
            ]))
    func dropOrder(name: String, textsFromLastToFirst: [String]) throws {
        let scenario = try Scenario.named(name)
        let narrowest = try textsFromLastToFirst.map { text in
            try #require(Self.widths.first { scenario.output(columns: $0, colors: .none).contains(text) })
        }
        #expect(zip(narrowest, narrowest.dropFirst()).allSatisfy(<))
    }

    @Test("A long name is cut in the middle before anything leaves for it")
    func longBranch() throws {
        let output = try Scenario.named("60-character branch").output(columns: 130, colors: .none).shown
        #expect(output.contains("🌿 feature/APP-12…or-dark-theme – 5 staged, 8 unstaged, +212 −48 lines   "))
    }

    @Test(
        "Whatever the width, no line is too wide, all right sides begin in the same column, and only names and sentences are cut",
        arguments: Scenario.all)
    func everyWidth(scenario: Scenario) {
        let icons: Set<Character> = [
            "🧠", "✅", "❌", "👥", "🕐", "💾", "🧊", "🟢", "🟡", "🔴", "⚪", "🔄", "⚡", "🔧",
        ]
        let texts = { (columns: Int, rows: Int?) in
            scenario.lines(columns: columns, rows: rows).map { $0.runs.map(\.text) }
        }
        // Everything in full, and what stands in for something else.
        let full = Set((texts(1000, nil) + texts(1000, 24) + [["*", "Session: ", "All: ", "/min"]]).joined())
        let whole = full.union(full.map { $0.replacing(/\ commits?|limits (?=updated)/, with: "") })
        for columns in Self.widths {
            let lines = texts(columns, nil)
            // In a low window there are other lines.
            let all = lines + ([60, 80, 100, 130, 180, 240].contains(columns) ? texts(columns, 24) : [])
            #expect(all.allSatisfy { $0.joined().columnsShown <= max(0, columns - 4) })
            let cut = all.joined().filter { !whole.contains($0) && !$0.contains("…") && !$0.allSatisfy { $0 == " " } }
            // In less than that, there is not even room for a label and a number.
            #expect(cut.isEmpty || columns < 60, "\(cut) in \(columns) columns")
            let starts = lines.map { $0.joined() }.compactMap { line in
                line.indices.dropFirst().last { icons.contains(line[$0]) }.map { TextWidth.of(line[..<$0]) }
            }
            #expect(Set(starts).isSubset(of: [columns - 4 - LineLayout.rightWidth(in: columns - 4)]))
        }
    }

    @Test("A warning about the numbers stays when there is little room, and good news does not")
    func warnings() throws {
        for (name, warning) in [("API error", "🔴 API error"), ("Old usage data", "updated 2h 30m ago")] {
            for (limits, verdict) in [("Full data, on pace", "48%"), ("Over pace", "62% – runs out in 1h 44m")] {
                var scenario = try Scenario.named(limits)
                scenario.activity = try Scenario.named(name).activity
                for columns in 70...140 {
                    let text = scenario.output(columns: columns, colors: .none)
                    #expect(text.contains(warning) && text.contains(verdict), "\(columns) columns")
                }
            }
        }
        #expect(try !Scenario.named("Full data, on pace").output(columns: 90, colors: .none).contains("API ok"))
    }

    @Test("In a low window, the lines leave that say the least about this session")
    func lowWindow() throws {
        let scenario = try Scenario.named("Full data, on pace")
        let icons = { (rows: Int) in scenario.lines(columns: 200, rows: rows).compactMap(\.runs.first?.text.first) }
        #expect(icons(40) == ["📁", "🔀", "💬", "🏁", "📊", "⏳", "⏳", "💰", "🌐", "🧰", "💡", "🚀"])
        #expect(icons(39) == ["📁", "🔀", "💬", "🏁", "📊", "⏳", "⏳", "💰", "🌐", "💡", "🚀"])
        #expect(icons(36) == ["📁", "🔀", "💬", "🏁", "📊", "⏳", "⏳", "💰", "💡", "🚀"])
        #expect(icons(33) == ["📁", "💬", "🏁", "📊", "⏳", "⏳", "💰", "💡", "🚀"])
        // Everything about one session fits into the smallest usual window.
        #expect(icons(24) == ["📁", "💬", "🏁", "📊", "⏳", "⏳", "💰", "💡", "🚀"])
        #expect(icons(23) == ["📁", "💬", "🏁", "📊", "⏳", "⏳", "💰", "💡"])
        #expect(icons(21) == ["📁", "💬", "🏁", "📊", "⏳", "⏳", "💰"])
        #expect(icons(18) == ["📁", "🏁", "📊", "⏳", "⏳", "💰"])
        #expect(icons(14) == ["📁", "📊", "⏳", "⏳", "💰"])
        #expect(icons(10) == ["📁", "📊", "⏳", "⏳"])
    }

    @Test("A pull request that has no line of its own is in the line of the branch, and never in both")
    func pullRequestInLowWindow() throws {
        let scenario = try Scenario.named("Full data, on pace")
        for rows in [10, 24, 33, 36, 60] {
            let text = scenario.lines(columns: 200, rows: rows).map(\.text)
            #expect(text[0].contains("| 🔀 PR #142 approved, CI passing") == (rows < 36))
            #expect(text.filter { $0.contains("#142") }.count == 1)
        }
        // What is wrong with it is there in every window that is wide enough for all that is wrong.
        for (name, problem) in [("CI failing", "CI failing"), ("PR in conflict", "has conflicts")] {
            let scenario = try Scenario.named(name)
            for columns in [60, 72, 80, 100, 200] {
                for rows in [10, 24, 33, 60] {
                    let text = scenario.lines(columns: columns, rows: rows).map(\.text)
                    #expect(text.contains { $0.contains("#142") && $0.contains(problem) }, "\(columns) x \(rows)")
                }
            }
        }
    }

    // MARK: Place

    @Test(
        "A repository goes by its configured name, then its own; a directory by the last part of its path",
        arguments: zip(
            [
                #"{"workspace": {"current_dir": "/a/b", "repo": {"name": "ios-sunny"}}}"#,
                #"{"workspace": {"current_dir": "/a/b", "repo": {"name": "other"}}}"#,
                #"{"workspace": {"current_dir": "/Users/you/notes/"}}"#, #"{"cwd": "/a/tmp1"}"#,
                #"{"cwd": "/Users/you"}"#, #"{"cwd": "/"}"#, "{}",
            ], ["weather-app", "other", "notes", "try-outs", "~", "/", "here"]))
    func place(json: String, expected: String) {
        let configuration = Configuration(repoNames: ["ios-sunny": "weather-app", "tmp1": "try-outs"])
        #expect(StatusLine.text(for: json, configuration: configuration) == ["📁 " + expected])
    }

    @Test("A merge request of GitLab is called what it is")
    func mergeRequest() {
        #expect(
            StatusLine.text(for: #"{"cwd": "/a", "pr": {"number": 7, "kind": "mr"}}"#) == [
                "📁 a", "🔀 MR !7        open",
            ])
    }

    // MARK: Context

    @Test(
        "The context says how much is left until it is compacted, and what the model could hold beyond that",
        arguments: zip(
            [
                #"{"used_percentage": 23, "total_input_tokens": 232418, "context_window_size": 1000000}"#,
                #"{"used_percentage": 58, "total_input_tokens": 232418, "context_window_size": 1000000}"#,
                #"{"used_percentage": 93, "total_input_tokens": 930000, "context_window_size": 1000000}"#,
                #"{"used_percentage": 0, "total_input_tokens": 0, "context_window_size": 1000000}"#,
                #"{"used_percentage": 0, "total_input_tokens": 1900, "context_window_size": 1000000}"#,
                #"{"used_percentage": 100, "total_input_tokens": 1000000, "context_window_size": 1000000}"#,
                #"{"used_percentage": 100, "total_input_tokens": 400100, "context_window_size": 1000000}"#,
                #"{"used_percentage": 100, "total_input_tokens": 431000, "context_window_size": 1000000}"#,
                #"{"used_percentage": 37, "total_input_tokens": 12000, "context_window_size": 32768}"#,
                #"{"used_percentage": 58, "total_input_tokens": 232418}"#,
                #"{"used_percentage": 58, "context_window_size": 1000000}"#,
            ],
            [
                "[██░░░░░░░░] 24% – 735K of 967K left until auto-compact (1M max)",
                "[██████░░░░] 63% – 135K of 367K left until auto-compact (1M max)",
                "[█████████░] 96% – compact now, 37K of 967K left until auto-compact (1M max)",
                "[░░░░░░░░░░] 0% – nothing used yet (1M max)",
                "[░░░░░░░░░░] 0% – 2K used (1M max)",
                "[██████████] 100% – compact now, 0 of 967K left until auto-compact (1M max)",
                "[██████████] 100% – compact now, 0 of 367K left until auto-compact (1M max)",
                "[██████████] 100% – compact now, 431K used (1M max)",
                "[███░░░░░░░] 37% – 21K of 33K left",
                "[█████░░░░░] 58%",
                "[█████░░░░░] 58%",
            ]))
    func contextSize(window: String, expected: String) {
        #expect(
            StatusLine.text(for: #"{"context_window": \#(window)}"#) == ["📁 here", "📊 Context      " + expected])
    }

    @Test("Where Claude Code compacts nothing by itself, all of the window counts, from the beginning on")
    func withoutAutoCompact() throws {
        let text = { (autoCompact: AutoCompact, percentage: Int) in
            let use = #""used_percentage": \#(percentage), "total_input_tokens": \#(percentage * 10_000)"#
            let json = #"{"context_window": {\#(use), "context_window_size": 1000000}}"#
            let input = try #require(StatusInput(json: Data(json.utf8)))
            return StatusLayout(input: input, now: 0, calendar: Scenario.calendar, autoCompact: autoCompact)
                .context.line(columns: 200).text
        }
        #expect(
            try text(AutoCompact(isOn: false), 93) == "📊 Context      [█████████░] 93% – compact now, 70K of 1M left")
        #expect(try text(AutoCompact(isOn: false), 0) == "📊 Context      [░░░░░░░░░░] 0% – 1M of 1M left")
        // Somebody wants it earlier.
        #expect(
            try text(AutoCompact(share: 95), 93)
                == "📊 Context      [█████████░] 97% – compact now, 20K of 950K left until auto-compact (1M max)")
    }

    @Test(
        "Before the first answer, which brings the percentage, the context is empty; without one later, its size is known",
        arguments: zip(
            [0, 30_000],
            ["📊 Context      [░░░░░░░░░░] 0% – nothing used yet (1M max)", "📊 Context      30K of 1M used"]))
    func contextWithoutPercentage(tokens: Int, expected: String) {
        let window =
            #"{"used_percentage": null, "total_input_tokens": \#(tokens), "context_window_size": 1000000}"#
        #expect(StatusLine.text(for: #"{"context_window": \#(window)}"#) == ["📁 here", expected])
    }

    @Test("From a compaction to the next answer, nobody says that the context is empty, because it is not")
    func compacted() {
        let context = #""context_window": {"used_percentage": null, "total_input_tokens": 0}"#
        let text = { (cache: String, columns: Int) in
            StatusLine.text(for: "{\(context), \(cache)}", columns: columns).last
        }
        #expect(text(#""prompt_cache": {}"#, 200) == "📊 Context      compacted, its size follows with the next answer")
        #expect(text(#""prompt_cache": {}"#, 60) == "📊 Context      compacted")
        #expect(text(#""prompt_cache": null"#, 200) == "📊 Context      [░░░░░░░░░░] 0%")
    }

    // MARK: Cost

    @Test(
        "A total says since when it counts, as long as that is not a whole month",
        arguments: zip(
            [
                CostLedger.Totals(today: 1, month: 2),
                .init(today: 1, month: 2, monthBegins: .day(.init(rawValue: 20_270_111))),
                .init(month: 2, monthBegins: .moment(1_799_990_000)), .init(),
            ],
            [
                " / all sessions: $1.00 today, $2.00 this month", " / all sessions: $1.00 today, $2.00 since Jan 11",
                " / all sessions: $2.00 since 5:13 AM", "",
            ]))
    func totals(spending: CostLedger.Totals, expected: String) throws {
        let input = try #require(StatusInput(json: Data(#"{"cost": {"total_cost_usd": 3}}"#.utf8)))
        let layout = StatusLayout(
            input: input, spending: spending, now: Scenario.now.timeIntervalSince1970, calendar: Scenario.calendar,
            limits: .init(awaited: .answer))
        let line = layout.lines(columns: 200).last?.text
        #expect(line == "💰 Cost         $3.00 this session" + expected)
    }

    @Test("In a narrow window the month leaves first, and it is still said that the other total is about all sessions")
    func narrowTotals() throws {
        let line = { try Scenario.named("After a new login").lines(columns: $0).map(\.text) }
        let cost = { (columns: Int) in try line(columns).first { $0.hasPrefix("💰") } ?? "" }
        let start = "💰 Cost         $1,234.50 since 2:24 AM"
        #expect(
            try cost(180).hasPrefix(
                "💰 Cost         $1,234.50 this session since 2:24 AM / all sessions: $2,345.60 today, $12,345.70 this month   "
            ))
        #expect(try cost(150).hasPrefix(start + " / all sessions: $2,345.60 today, $12,345.70 this month   "))
        #expect(try cost(130).hasPrefix(start + " / all sessions: $2,345.60 today   "))
        #expect(try cost(90) == start + " / all sessions: $2,345.60 today")
        // Then there is room again to say whose it is.
        #expect(try cost(64) == "💰 Cost         $1,234.50 this session since 2:24 AM")
        #expect(try cost(50) == start)
    }

    @Test("It says whose the cost is wherever there is room for that, also on the first day and without any total")
    func ownerOfTheCost() throws {
        let json = #"{"session_id": "a", "cost": {"total_cost_usd": 3, "total_duration_ms": 5000}}"#
        let input = try #require(StatusInput(json: Data(json.utf8)))
        let now = Scenario.now.timeIntervalSince1970
        var activity = Activity()
        activity.counted = .since(now - 5)
        let cost = { (spending: CostLedger.Totals, columns: Int) in
            StatusLayout(
                input: input, activity: activity, spending: spending, now: now, calendar: Scenario.calendar,
                limits: .init(awaited: .answer)
            ).cost.line(columns: columns).text
        }
        let first = CostLedger.Totals(month: 7, monthBegins: .moment(now - 60))
        let start = "💰 Cost         $3.00"
        #expect(cost(first, 90) == start + " this session since 7:59 AM / all sessions: $7.00 since 7:59 AM")
        #expect(cost(first, 80) == start + " since 7:59 AM / all sessions: $7.00 since 7:59 AM")
        #expect(cost(first, 60) == start + " this session since 7:59 AM")
        #expect(cost(.init(), 60) == start + " this session since 7:59 AM")
        #expect(cost(.init(), 40) == start + " since 7:59 AM")
    }

    // MARK: Advice

    /// The numbers and what is said about them, in the order of the lines.
    private func readings(_ json: String) throws -> [Run] {
        let input = try #require(StatusInput(json: Data(json.utf8)))
        let now = Scenario.now.timeIntervalSince1970
        let limits = LimitReadings(known: input.limits.mapValues { .open($0, nil) })
        return StatusLayout(input: input, now: now, calendar: Scenario.calendar, limits: limits).lines(columns: 1000)
            .flatMap(\.runs).filter { run in
                Level.allCases.contains { [.state($0), .limit($0)].contains(run.tone) } && !run.text.contains("█")
            }
    }

    @Test(
        "Nothing to do below 70 %, compact soon below 90 %, and now from there on, judged by the number shown",
        arguments: zip(
            [0, 69.99, 70, 89.99, 90, 104],
            [
                [Run("", .state(.good)), Run("0%", .state(.good))], [Run("69%", .state(.good))],
                [Run("70%", .state(.warning)), Run("compact soon", .state(.warning))],
                [Run("89%", .state(.warning)), Run("compact soon", .state(.warning))],
                [Run("90%", .state(.critical)), Run("compact now", .state(.critical))],
                [Run("104%", .state(.critical)), Run("compact now", .state(.critical))],
            ]))
    func context(percentage: Double, expected: [Run]) throws {
        #expect(try readings(#"{"context_window": {"used_percentage": \#(percentage)}}"#) == expected)
    }

    @Test(
        "A limit always says where it is heading, and turns red once 90 % is used and it will run out",
        arguments: zip(
            [
                (48, 7800), (62, 7800), (94, 7800), (89, 17_100), (90, 17_100), (100, 2520), (0, 7800), (98, 60),
                (50, 9000),
            ],
            [
                [Run("48%", .limit(.good)), Run("on track for 84%", .limit(.good))],
                [Run("62%", .limit(.warning)), Run("runs out in 1h 44m", .limit(.warning))],
                [Run("94%", .limit(.critical)), Run("runs out in 10m", .limit(.critical))],
                [Run("89%", .limit(.good)), Run("too early for an estimate", .limit(.good))],
                [Run("90%", .limit(.critical)), Run("nearly used up", .limit(.critical))],
                [Run("100%", .limit(.critical)), Run("limit reached", .limit(.critical))],
                [Run("", .limit(.good)), Run("0%", .limit(.good)), Run("less than 1% used", .limit(.good))],
                [Run("98%", .limit(.good)), Run("on track for 98%", .limit(.good))],
                [Run("50%", .limit(.good)), Run("on track for 99%", .limit(.good))],
            ]))
    func limit(state: (percentage: Int, secondsLeft: Int), expected: [Run]) throws {
        let reset = Int(Scenario.now.timeIntervalSince1970) + state.secondsLeft
        let limit = #"{"used_percentage": \#(state.percentage), "resets_at": \#(reset)}"#
        #expect(try readings(#"{"rate_limits": {"five_hour": \#(limit)}}"#) == expected)
    }

    @Test("A limit that does not say when it resets has no estimate, and one of a company has its own name")
    func otherLimits() {
        let text = { (name: String, more: String) in
            StatusLine.text(for: #"{"rate_limits": {"\#(name)": {"used_percentage": 41\#(more)}}}"#).last
        }
        #expect(text("seven_day", "") == "⏳ Weekly limit [████░░░░░░] 41%")
        #expect(
            text("spend_limit", #", "resets_at": 1801440000"#)
                == "⏳ Spend limit  [████░░░░░░] 41% – resets in 16d 16h (Feb 1)")
        #expect(
            text("spend_limit", #", "resets_at": 1801440000, "period": "monthly""#)
                == "⏳ Spend limit  [████░░░░░░] 41% – on track for 88% based on your average usage since Jan 1, resets in "
                + "16d 16h (Feb 1)")
    }

    @Test("Limits that are not open say why there is no number")
    func limitsWithoutNumbers() throws {
        let text = { (limits: LimitReadings) in
            let input = try #require(StatusInput(json: Data("{}".utf8)))
            let layout = StatusLayout(
                input: input, now: Scenario.now.timeIntervalSince1970, calendar: Scenario.calendar, limits: limits)
            return layout.lines(columns: 200).last?.text
        }
        #expect(
            try text(.init(awaited: .answer)) == "⏳ Limits       not known yet – the next answer will tell")
        #expect(
            try text(.init(awaited: .usage)) == "⏳ Limits       not known yet – Claude Code is looking them up")
        #expect(
            try text(.init(known: [.sevenDay: .reset, .fiveHour: .reset]))
                == "⏳ Weekly limit has reset")
    }

    /// The lines about limits and cost in a wide window, where there are no limits that anybody knows of.
    private func usage(
        _ spending: CostLedger.Totals, account: CostLedger.Totals.Month? = nil,
        now: Double = Scenario.now.timeIntervalSince1970, columns: Int = 300
    ) throws -> [String] {
        let input = try #require(StatusInput(json: Data(#"{"cost": {"total_cost_usd": 1.5}}"#.utf8)))
        var layout = StatusLayout(input: input, now: now, calendar: Scenario.calendar)
        layout.spending = spending
        // Most people have one account.
        let since: Double? = if case .moment(let time) = spending.monthBegins { time } else { nil }
        layout.spending.account =
            account ?? spending.month.map { .init(cost: $0, begins: spending.monthBegins, since: since) }
        layout.arrangement = Arrangement(lines: [.limits, .cost], hasRightSide: false)
        return layout.lines(columns: columns).map(\.text)
    }

    @Test("Without limits, it says what the month has cost and what it is going to be, and the cost does not repeat it")
    func usageOfAMonth() throws {
        // At 8:00 AM on January 15, 344 of 744 hours are over.
        #expect(
            try usage(.init(today: 31.4, month: 310.2)) == [
                "⏳ Usage        $310.20 this month – on track for $671 by Jan 31 based on your average usage",
                "💰 Cost         $1.50 this session / all sessions: $31.40 today",
            ])
        #expect(try usage(.init(today: 31.4, month: 310.2), columns: 70)[0].hasSuffix("on track for $671 by Jan 31"))
        #expect(try usage(.init(today: 31.4, month: 310.2), columns: 60)[0].hasSuffix("this month – on track for $671"))
        #expect(try usage(.init(today: 31.4, month: 310.2), columns: 40)[0] == "⏳ Usage        $310.20 this month")
        #expect(
            try usage(.init(today: 0, month: 0)) == [
                "⏳ Usage        $0.00 this month", "💰 Cost         $1.50 this session / all sessions: $0.00 today",
            ])
        // Without a session, there is nothing to say about limits either.
        #expect(try usage(.init()) == ["💰 Cost         $1.50 this session"])
    }

    @Test("With several accounts on one Mac, it is about the one of the session, and the cost is about all of them")
    func usageOfOneAccount() throws {
        #expect(
            try usage(.init(today: 31.4, month: 310.2), account: .init(cost: 34.4)) == [
                "⏳ Usage        $34.40 this month – on track for $75 by Jan 31 based on your average usage",
                "💰 Cost         $1.50 this session / all sessions: $31.40 today, $310.20 this month",
            ])
        // It can have begun later than the others.
        let account = CostLedger.Totals.Month(
            cost: 104, begins: .day(.init(rawValue: 20_270_111)), since: Scenario.now.timeIntervalSince1970 - 104 * 3600
        )
        #expect(
            try usage(.init(today: 31.4, month: 310.2), account: account)[0]
                == "⏳ Usage        $104.00 since Jan 11 – on track for $504 by Jan 31 based on your average usage")
        // The same number is not said twice, however it was added up.
        #expect(
            try usage(.init(today: 1, month: 0.1 + 0.2), account: .init(cost: 0.3))[1]
                == "💰 Cost         $1.50 this session / all sessions: $1.00 today")
    }

    @Test("What counts since a later day is only spread over the time since then, and half a day is too early for that")
    func usageSince() throws {
        let now = Scenario.now.timeIntervalSince1970
        // It counts since 8:00 PM of January 11, which is 84 hours ago, and 400 are left.
        let yesterday = { (hours: Double) in
            CostLedger.Totals.Month(
                cost: hours, begins: .day(.init(rawValue: 20_270_111)), since: now - hours * 3600)
        }
        #expect(
            try usage(.init(today: 1, month: 500), account: yesterday(84))[0]
                == "⏳ Usage        $84.00 since Jan 11 – on track for $484 by Jan 31 based on your average usage")
        // The day before can have been only an hour ago.
        #expect(
            try usage(.init(today: 1, month: 500), account: yesterday(9))[0]
                == "⏳ Usage        $9.00 since Jan 11 – too early for an estimate")
        #expect(
            try usage(.init(month: 12, monthBegins: .moment(now - 12 * 3600)))[0]
                == "⏳ Usage        $12.00 since yesterday – on track for $412 by Jan 31 based on your average usage")
        #expect(
            try usage(.init(month: 12, monthBegins: .moment(now - 12 * 3600 + 1)))[0]
                == "⏳ Usage        $12.00 since 8:00 PM – too early for an estimate")
        // On the first of February, half an hour before noon and at noon.
        #expect(
            try usage(.init(today: 5, month: 5), now: 1_801_481_400)[0]
                == "⏳ Usage        $5.00 this month – too early for an estimate")
        #expect(
            try usage(.init(today: 5, month: 5), now: 1_801_483_200)[0]
                == "⏳ Usage        $5.00 this month – on track for $280 by Feb 28 based on your average usage")
    }

    @Test(
        "An estimate is never lower than what is spent already, and small ones have cents",
        arguments: [(0.1, "$0.22"), (1.45, "$3.14"), (4.62, "$9.99"), (4.63, "$11"), (310.2, "$671"), (310, "$671")])
    func estimates(spent: Double, estimate: String) throws {
        #expect(try usage(.init(today: 0, month: spent))[0].contains(" – on track for \(estimate) by Jan 31"))
    }

    @Test("At the end of a month, the estimate is what is spent, and not a dollar less")
    func lastHour() throws {
        // On January 31 at 11:59 PM.
        #expect(
            try usage(.init(today: 0, month: 12.45), now: 1_801_439_940)[0].contains(
                "$12.45 this month – on track for $13"))
    }

    @Test("Whoever has left out the cost sees no dollars with the limits, and the month is always on one line")
    func chosenLines() throws {
        let input = try #require(StatusInput(json: Data(#"{"cost": {"total_cost_usd": 1.5}}"#.utf8)))
        let lines = { (names: [LineName], height: Int?) in
            var layout = StatusLayout(
                input: input, activity: Activity(), now: Scenario.now.timeIntervalSince1970, calendar: Scenario.calendar
            )
            layout.spending = .init(today: 1, month: 2, account: .init(cost: 2))
            layout.arrangement = Arrangement(lines: names, hasRightSide: false, height: height)
            return layout.lines(columns: 200, limit: height ?? .max).map(\.text)
        }
        let cost = "💰 Cost         $1.50 this session / all sessions: $1.00 today"
        #expect(lines([.limits], nil) == ["⏳ Limits       none reported – see /usage"])
        #expect(lines([.cost], nil) == [cost + ", $2.00 this month"])
        #expect(lines([.cost, .limits], nil)[0] == cost)
        #expect(lines([.cost, .limits], 1) == [cost + ", $2.00 this month"])
    }

    @Test("Whoever has turned off the line about limits still sees the month with the cost")
    func monthWithoutLimits() throws {
        let input = try #require(StatusInput(json: Data(#"{"cost": {"total_cost_usd": 1.5}}"#.utf8)))
        var layout = StatusLayout(
            input: input, activity: Activity(), now: Scenario.now.timeIntervalSince1970, calendar: Scenario.calendar)
        layout.spending = .init(today: 1, month: 2, account: .init(cost: 2))
        layout.arrangement = Arrangement(lines: [.cost])
        #expect(
            layout.lines(columns: 200).map(\.text) == [
                "💰 Cost         $1.50 this session / all sessions: $1.00 today, $2.00 this month"
            ])
    }

    @Test(
        "How old the limits are is worth a warning once it is more than usual for them",
        arguments: [(1799.0, 1800.0, "🔄"), (1800, 1800, "🟡"), (4199, 4200, "🔄"), (4200, 4200, "🟡")])
    func age(seconds: Double, staleAfter: Double, icon: String) throws {
        let now = Scenario.now.timeIntervalSince1970
        var limits = LimitReadings(known: [
            .fiveHour: .open(.init(percentage: 5, resetsAt: now + 9000), nil),
            .sevenDay: .open(.init(percentage: 5, resetsAt: now + 90_000), nil),
        ])
        (limits.lookedUpAt, limits.staleAfter) = (now - seconds, staleAfter)
        let input = try #require(StatusInput(json: Data("{}".utf8)))
        let layout = StatusLayout(
            input: input, activity: Activity(), now: now, calendar: Scenario.calendar, limits: limits)
        #expect(layout.lines(columns: 200).map(\.text).joined().contains("\(icon) limits updated "))
    }

    @Test("An estimate says what it is based on, because the average and the last hour can be far apart")
    func basis() throws {
        let average = try Scenario.named("Over pace").output(columns: 360, colors: .none).shown
        #expect(average.contains("] 62% – runs out in 1h 44m based on your average usage since 5:10 AM, resets in"))
        #expect(average.contains("] 78% – runs out in 1d 2h based on your average usage since last Mon, resets in"))
        let lastHour = try Scenario.named("Over pace lately").output(columns: 360, colors: .none).shown
        #expect(
            lastHour.contains("] 48% – on track for 84% based on your average usage since 5:10 AM, resets in 2h 10m"))
        #expect(lastHour.contains("] 78% – runs out in 2h 26m based on your last hour, resets in 3d 1h (Mon 9:00 AM)"))
    }

    @Test("What a warning goes by stays longer than what an all-clear goes by")
    func basisInANarrowWindow() throws {
        let text = try Scenario.named("Over pace lately").output(columns: 120, colors: .none).shown
        #expect(text.contains("runs out in 2h 26m based on your last hour"))
        #expect(text.contains("on track for 84%, resets in"))
    }

    @Test(
        "The last hour is called so when most of it is known, and otherwise by its minutes, in steps of five",
        arguments: zip(
            [20, 34, 49, 50],
            ["your last 20 minutes", "your last 30 minutes", "your last 45 minutes", "your last hour"]))
    func lately(minutes: Int, expected: String) throws {
        let now = Scenario.now.timeIntervalSince1970
        var trend = LimitTrend(resetsAt: now + 7800, percentage: 40, heardAt: now - Double(minutes) * 60)
        for minute in 1...minutes {
            trend.record(40 + 40 * Double(minute) / Double(minutes), heardAt: now - Double(minutes - minute) * 60)
        }
        let layout = StatusLayout(
            input: try #require(StatusInput(json: Data("{}".utf8))), now: now, calendar: Scenario.calendar,
            limits: .init(known: [.fiveHour: .open(.init(percentage: 80, resetsAt: now + 7800), trend)]))
        #expect(layout.lines(columns: 200).last?.runs.map(\.text).contains("based on " + expected) == true)
    }

    // MARK: AI upgrades

    /// The last line for a find of a thing, some days after it came out.
    private func upgrade(daysAgo: Double?, installs: Int?, columns: Int = 200) -> Line? {
        let now = Scenario.now.timeIntervalSince1970
        let item = RadarItem(
            kind: .plugin, source: "", text: "", link: "https://a.b",
            date: daysAgo.map { Date(timeIntervalSince1970: now - $0 * 86_400) }, installs: installs)
        let find = UpgradeLog.Find(text: "swift-lsp finds type errors at once", name: "", why: "", item: item, at: .now)
        var layout = StatusLayout(
            input: StatusInput(json: Data("{}".utf8))!, now: now, calendar: Scenario.calendar)
        layout.upgrade = .find(find)
        return layout.lines(columns: columns).last
    }

    @Test(
        "A find says why it is worth a look: it is new, or many people use it",
        arguments: zip(
            [
                (0, 5), (0.4, 5), (1, 5), (6, nil), (7, 5), (29, nil), (30, 118_419), (nil, 118_419), (nil, 999),
                (nil, nil),
            ]
                as [(Double?, Int?)],
            [
                " (new today)", " (new yesterday)", " (new yesterday)", " (new this week)", " (new since Jan 8)",
                " (new since Dec 17)", " (118,419 installs)", " (118,419 installs)", "", "",
            ]))
    func merit(of thing: (daysAgo: Double?, installs: Int?), expected: String) throws {
        let line = try #require(upgrade(daysAgo: thing.daysAgo, installs: thing.installs))
        #expect(line.text == "🚀 AI upgrade   swift-lsp finds type errors at once" + expected)
        #expect(line.runs.compactMap(\.link?.address) == ["https://a.b"])
    }

    @Test(
        "Where there is no room for both, the reason goes before a word of the find does",
        arguments: [63, 62, 51, 50, 40, 20])
    func narrowUpgrade(columns: Int) throws {
        let text = try #require(upgrade(daysAgo: 0, installs: nil, columns: columns)).text
        #expect(text.contains("(new today)") == (columns >= 63))
        #expect(text.contains("at once") == (columns >= 51))
        #expect(TextWidth.of(text) <= columns)
        #expect(text.hasPrefix("🚀 AI upgrade"))
    }
}
