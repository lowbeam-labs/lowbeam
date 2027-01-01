import Foundation

/// A state of the status line, as the JSON, the git status and the totals that lead to it. `--demo` prints them all and
/// the snapshot tests pin them, so what is reviewed is what is tested.
struct Scenario: Sendable {
    /// 8:00 AM on a Friday.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    static let directory = "/Users/you/weather-app"

    var name: String
    var json: Data
    var git: GitStatus?
    var pullRequestDetails: PullRequestDetails? = passing
    var activity = busy
    var spending = CostLedger.Totals(today: 31.4, month: 310.2, account: .init(cost: 310.2))
    /// How many points of the weekly limit the last hour has used, if that is known.
    private var weeklyPointsLately: Double?
    /// When a limit is not what the JSON says.
    private var otherLimits: LimitReadings?
    var nextStep: NextStep? = .suggestion(
        "offline mode, so that saved places and their last forecast open without a connection")

    var upgrade: UpgradeStep? = .find(news)

    /// The full data with the given fields replaced.
    private init(
        _ name: String, _ changes: String = "{}",
        git: GitStatus? = GitStatus(head: .branch("main"), changes: someChanges, lines: someLines, ahead: 2, behind: 0)
    ) {
        self.name = name
        self.git = git
        json = Self.merged(Self.fullData, changes)
    }

    private init(_ name: String, unreadable text: String) {
        self.name = name
        json = Data(text.utf8)
    }

    /// The same with something else in it.
    private func changed(_ change: (inout Scenario) -> Void) -> Scenario {
        var scenario = self
        change(&scenario)
        return scenario
    }

    private func with(activity change: (inout Activity) -> Void) -> Scenario {
        changed { change(&$0.activity) }
    }

    private static let someChanges = GitStatus.Changes(staged: 5, unstaged: 8, added: 3, deleted: 1)
    private static let someLines = LineCount(added: 212, removed: 48)
    private static let day = 86_400.0
    private static let passing = PullRequestDetails(
        checks: .init(passed: 14), lines: LineCount(added: 1204, removed: 310))

    static let prices = [
        ModelPrice(model: "claude-opus-5-6", above: 0, input: 4, shortWrite: 5, longWrite: 8, read: 0.2)
    ]

    /// In the middle of a turn, with agents at work.
    private static let busy = {
        let time = now.timeIntervalSince1970
        var activity = Activity(agentsRunning: 3, longestAgent: 252, agentsDone: 12)
        activity.began = time - 2830
        activity.tokensPerMinute = 820_000
        activity.dollarsPerHour = 21.3
        activity.latency = 14
        activity.contextGrowth = 45
        activity.totals = ConversationTotals(
            compactions: 7, skills: ["swiftui": 4, "code-review": 2, "swift-testing": 2, "simplify": 1],
            tools: ["Bash": 412, "Edit": 31, "Write": 7, "WebSearch": 3])
        activity.work = .tool("Run the unit tests", others: 0, since: time - 72)
        let pace = Plan.Pace(done: 7, seconds: 3780, changes: 7)
        let plan = Plan(done: 7, total: 12, unit: "screens", pace: pace, lastDone: time - 20)
        activity.arrival = .expected(in: 2700, .plan(plan, each: 540), .good)
        activity.lastAnswer = time - 80
        activity.everywhere = .init(
            sessions: 3, working: 2, agentsRunning: 24, tokensPerMinute: 18_600_000, dollarsPerHour: 164.2)
        return activity
    }()

    /// Found on the day it came out.
    private static let news = UpgradeLog.Find(
        text: "/doctor prompt-audit now checks saved notes, so rules that make Claude write worse can be found",
        name: "/doctor prompt-audit", why: "",
        item: RadarItem(
            kind: .news, source: "Claude Code", text: "", link: "https://github.com/anthropics/claude-code/releases",
            date: now),
        at: now)

    /// Not new, but used by many.
    private static let plugin = UpgradeLog.Find(
        text: "swift-lsp shows Claude type errors after each edit, so they surface before the tests run",
        name: "swift-lsp", why: "",
        item: RadarItem(
            kind: .plugin, source: "Anthropic's plugin marketplace", text: "", link: "https://github.com/anthropics",
            installs: 118_419),
        at: now)

    func limits(of input: StatusInput) -> LimitReadings {
        if let otherLimits { return otherLimits }
        return LimitReadings(
            known: input.limits.reduce(into: [:]) { known, limit in
                known[limit.key] = .open(limit.value, limit.key == .sevenDay ? trend(of: limit.value) : nil)
            })
    }

    /// An hour ago, the weekly limit stood lower by what the scenario says.
    private func trend(of limit: StatusInput.Limit) -> LimitTrend? {
        guard let points = weeklyPointsLately, let resetsAt = limit.resetsAt else { return nil }
        let start = Self.now.timeIntervalSince1970 - 3600
        var trend = LimitTrend(resetsAt: resetsAt, percentage: limit.percentage - points, heardAt: start)
        for minute in 1...60 {
            trend.record(limit.percentage - points * Double(60 - minute) / 60, heardAt: start + Double(minute) * 60)
        }
        return trend
    }

    private static func merged(_ base: String, _ changes: String) -> Data {
        let objects = [base, changes].map { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        let merged = (objects[0] ?? [:]).merging(objects[1] ?? [:]) { $1 }
        return (try? JSONSerialization.data(withJSONObject: merged, options: .sortedKeys)) ?? Data()
    }

    private static let fullData = """
        {
          "session_id": "demo",
          "session_name": "Rain cards",
          "workspace": {
            "current_dir": "/Users/you/weather-app",
            "repo": {"host": "github.com", "owner": "example", "name": "weather-app"}
          },
          "pr": {
            "number": 142,
            "url": "https://github.com/example/weather-app/pull/142",
            "review_state": "approved"
          },
          "model": {"id": "claude-opus-5-6", "display_name": "Opus 5.6"},
          "effort": {"level": "high"},
          "context_window": {"used_percentage": 58, "total_input_tokens": 580000, "context_window_size": 1000000},
          "rate_limits": {
            "five_hour": {"used_percentage": 48, "resets_at": 1800007800},
            "seven_day": {"used_percentage": 41, "resets_at": 1800262800}
          },
          "prompt_cache": {
            "caching_observed": true, "warm": true, "ttl": "1h", "hit_ratio": 0.94, "cache_write_tokens": 890000
          },
          "cost": {
            "total_cost_usd": 12.85,
            "total_duration_ms": 2820000,
            "total_api_duration_ms": 910000,
            "total_lines_added": 5230,
            "total_lines_removed": 1940
          }
        }
        """
}

extension Scenario {
    static let all = [
        Scenario("Full data, on pace"),
        Scenario(
            "Compact soon",
            """
            {
              "context_window": {"used_percentage": 74, "total_input_tokens": 740000, "context_window_size": 1000000},
              "pr": {"number": 142, "review_state": "changes_requested"}
            }
            """),
        Scenario(
            "Compact now",
            """
            {
              "context_window": {"used_percentage": 93, "total_input_tokens": 930000, "context_window_size": 1000000},
              "pr": {"number": 142, "review_state": "pending"}
            }
            """),
        Scenario(
            "Compacts at 400K",
            """
            {
              "context_window": {"used_percentage": 58, "total_input_tokens": 232000, "context_window_size": 1000000}
            }
            """),
        Scenario(
            "Over pace",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 62, "resets_at": 1800007800},
                "seven_day": {"used_percentage": 78, "resets_at": 1800262800}
              }
            }
            """),
        Scenario(
            "Over pace lately",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 48, "resets_at": 1800007800},
                "seven_day": {"used_percentage": 78, "resets_at": 1800262800}
              }
            }
            """
        ).changed { $0.weeklyPointsLately = 9 },
        Scenario(
            "Over pace, nearly out",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 94, "resets_at": 1800007800},
                "seven_day": {"used_percentage": 41, "resets_at": 1800262800}
              }
            }
            """),
        Scenario(
            "Limit reached",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 100, "resets_at": 1800002520},
                "seven_day": {"used_percentage": 41, "resets_at": 1800262800}
              }
            }
            """),
        Scenario(
            "Too early to project",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 9, "resets_at": 1800017100},
                "seven_day": {"used_percentage": 41, "resets_at": 1800262800}
              }
            }
            """),
        Scenario(
            "Limits at 0%",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 0, "resets_at": 1800007800},
                "seven_day": {"used_percentage": 0, "resets_at": 1800262800}
              }
            }
            """),
        Scenario(
            "One limit", #"{"rate_limits": {"seven_day": {"used_percentage": 41, "resets_at": 1800262800}}}"#),
        Scenario("No rate limits", #"{"rate_limits": null}"#),
        Scenario("Limits not known yet").changed { $0.otherLimits = LimitReadings(awaited: .answer) },
        Scenario("Limits are looked up").changed { $0.otherLimits = LimitReadings(awaited: .usage) },
        Scenario("Limit has reset").changed {
            $0.otherLimits = LimitReadings(known: [
                .fiveHour: .reset, .sevenDay: .open(.init(percentage: 41, resetsAt: 1_800_262_800), nil),
            ])
        },
        Scenario(
            "Spend limit",
            """
            {
              "rate_limits": {
                "spend_limit": {
                  "used_percentage": 63, "resets_at": 1801440000, "used_usd": 314.12, "limit_usd": 500, "period": "monthly"
                }
              }
            }
            """),
        Scenario(
            "Compacted",
            """
            {
              "context_window": {
                "used_percentage": null, "total_input_tokens": 0, "context_window_size": 1000000, "current_usage": null
              }
            }
            """),
        Scenario("First month").changed {
            $0.spending = .init(today: 31.4, month: 86.05, monthBegins: .day(.init(rawValue: 20_270_111)))
        },
        Scenario("Cold cache", #"{"prompt_cache": {"caching_observed": true, "warm": false}}"#),
        Scenario("Waiting for you").with { activity in
            (activity.agentsRunning, activity.longestAgent, activity.agentsFailed) = (0, nil, 2)
            activity.work = .waiting(since: now.timeIntervalSince1970 - 540)
            activity.arrival = .over(.completed, at: now.timeIntervalSince1970 - 540, took: 1690)
        },
        Scenario("Paused with steps left").with { activity in
            let time = now.timeIntervalSince1970
            let pace = Plan.Pace(done: 2, seconds: 1100, changes: 2)
            let plan = Plan(done: 2, total: 5, unit: "steps", pace: pace, lastDone: time - 600)
            (activity.agentsRunning, activity.longestAgent) = (0, nil)
            activity.work = .waiting(since: time - 540)
            activity.arrival = .over(.completed, at: time - 540, took: 1690, unfinished: plan)
        },
        Scenario("Interrupted").with { activity in
            activity.agentsRunning = 0
            activity.work = .waiting(since: now.timeIntervalSince1970 - 20)
            activity.arrival = .over(.interrupted, at: now.timeIntervalSince1970 - 20, took: 95)
        },
        Scenario("Completed, server runs").with { activity in
            activity.agentsRunning = 0
            activity.work = .waiting(since: now.timeIntervalSince1970 - 5400)
            activity.arrival = .over(
                .completed, at: now.timeIntervalSince1970 - 5400, took: 42, beside: ["Start the forecast server"])
        },
        Scenario("Stopped by an error").with { activity in
            activity.agentsRunning = 0
            activity.trouble = Trouble(error: "rate_limit", time: now.timeIntervalSince1970 - 5000)
            activity.work = .waiting(since: now.timeIntervalSince1970 - 5000)
            activity.arrival = .over(.stopped, at: now.timeIntervalSince1970 - 5000, took: 1690)
        },
        Scenario(
            "Waiting for a limit",
            """
            {
              "rate_limits": {
                "five_hour": {"used_percentage": 100, "resets_at": 1800005400},
                "seven_day": {"used_percentage": 41, "resets_at": 1800262800}
              }
            }
            """
        ).with { activity in
            let time = now.timeIntervalSince1970
            activity.agentsRunning = 0
            activity.trouble = Trouble(error: "rate_limit", time: time - 5000)
            activity.work = .paused(.limit, since: time - 5000)
            activity.arrival = .pause(until: time + 5400)
        },
        Scenario("Completed with a pause").with { activity in
            let time = now.timeIntervalSince1970
            activity.agentsRunning = 0
            activity.work = .waiting(since: time - 120)
            activity.arrival = .over(.completed, at: time - 120, took: 17_340, paused: 15_600)
        },
        Scenario("Waiting for agents").with { activity in
            activity.work = .agents(since: now.timeIntervalSince1970 - 95)
            activity.arrival = .expected(in: 660, .similar(.agent, 9, of: 12), .good)
        },
        Scenario("Waiting for a command").with { activity in
            activity.agentsRunning = 0
            activity.work = .background("Build and test the app", others: 1, since: now.timeIntervalSince1970 - 610)
            activity.arrival = .expected(in: 1100, .similar(.command, 6, of: 8), .warning)
        },
        Scenario("Waiting for news").with { activity in
            activity.agentsRunning = 0
            activity.work = .background("errors in the server log", others: 0, since: now.timeIntervalSince1970 - 30)
            activity.arrival = .news
        },
        Scenario("Thinking").with { activity in
            activity.work = .thinking(since: now.timeIntervalSince1970 - 8)
            activity.arrival = .expected(in: 1500, .similar(.request, 9, of: 12), .good)
        },
        Scenario("Question").with { activity in
            activity.agentsRunning = 0
            activity.work = .question(since: now.timeIntervalSince1970 - 130)
            activity.arrival = .answer
        },
        Scenario("Session not saved").with { $0 = Activity(isSaved: false, totals: ConversationTotals()) },
        Scenario(
            "After a new login",
            #"""
            {
              "cost": {
                "total_cost_usd": 1234.5, "total_duration_ms": 20160000, "total_lines_added": 12345,
                "total_lines_removed": 678
              }
            }
            """#
        ).changed { $0.spending = .init(today: 2345.6, month: 12_345.7) }.with { activity in
            let time = now.timeIntervalSince1970
            (activity.began, activity.counted) = (time - 73 * day, .since(time - 20_160))
            activity.cacheCountedSince = time - 8 * day
            activity.totals?.tools = ["Bash": 123_456, "Edit": 4321]
        },
        Scenario("Resumed after a login").with { activity in
            let time = now.timeIntervalSince1970
            (activity.began, activity.counted) = (time - 3 * day, .since(time - 40_000))
            activity.cacheCountedSince = time - 1500
        },
        Scenario("Goes on after a crash").with { activity in
            activity.counted = .incomplete
            activity.cacheCountedSince = now.timeIntervalSince1970 - 1500
        },
        Scenario("Next round").with { activity in
            activity.agentsRunning = 0
            activity.work = .scheduled(since: now.timeIntervalSince1970 - 400)
            activity.arrival = .round(.init(time: now.timeIntervalSince1970 + 260, delay: 300))
        },
        Scenario("Round is due").with { activity in
            activity.agentsRunning = 0
            activity.work = .scheduled(since: now.timeIntervalSince1970 - 660)
            activity.arrival = .round(.init(time: now.timeIntervalSince1970 - 60, delay: 0))
        },
        Scenario("Round without a time").with { activity in
            activity.agentsRunning = 0
            activity.work = .scheduled(since: now.timeIntervalSince1970 - 660)
            activity.arrival = .round(nil)
        },
        Scenario("Longer than usual").with { $0.arrival = .expected(in: 2400, .similar(.request, 3, of: 4), .warning) },
        Scenario("Longer than ever").with { $0.arrival = .expected(in: 7200, .guess(.enough), .critical) },
        Scenario("First request").with { $0.arrival = .expected(in: 180, .guess(.nothing), .warning) },
        Scenario("Many small steps").with { activity in
            let time = now.timeIntervalSince1970
            let pace = Plan.Pace(done: 2172, seconds: 200_000, changes: 40)
            let plan = Plan(done: 1234, total: 5678, unit: "files", pace: pace, lastDone: time)
            activity.arrival = .expected(in: 400_000, .plan(plan, each: 92 / 4), .good)
        },
        Scenario("API error").with {
            $0.trouble = Trouble(error: "server_error", time: now.timeIntervalSince1970 - 50)
        },
        Scenario("Old usage data").with { $0.lastAnswer = now.timeIntervalSince1970 - 9000 },
        Scenario("Only this session").with { $0.everywhere = .init() },
        Scenario("Quiet session").with { activity in
            activity.agentsRunning = 0
            activity.agentsDone = 0
            activity.totals = ConversationTotals()
            activity.contextGrowth = nil
        },
        Scenario("CI running").changed { $0.pullRequestDetails?.checks = .init(passed: 11, pending: 3) },
        Scenario("CI failing").changed { $0.pullRequestDetails?.checks = .init(passed: 11, failed: 2, pending: 1) },
        Scenario("PR in conflict").changed { $0.pullRequestDetails?.hasConflicts = true },
        Scenario("First day").changed {
            $0.spending = .init(month: 18.6, monthBegins: .moment(1_799_990_000))
            ($0.nextStep, $0.upgrade) = (.awaited, .awaited)
        },
        Scenario("New project").changed { $0.nextStep = .open },
        Scenario("Ideas postponed").changed { ($0.nextStep, $0.upgrade) = (.postponed, .postponed) },
        Scenario("Ideas failed").changed { ($0.nextStep, $0.upgrade) = (.failed, .failed) },
        Scenario("Popular upgrade").changed { $0.upgrade = .find(plugin) },
        Scenario(
            "First launch",
            """
            {
              "session_name": null,
              "pr": null,
              "context_window": {
                "used_percentage": null, "total_input_tokens": 0, "context_window_size": 1000000, "current_usage": null
              },
              "rate_limits": null,
              "prompt_cache": null,
              "cost": {"total_cost_usd": 0, "total_duration_ms": 2586, "total_api_duration_ms": 0}
            }
            """,
            git: GitStatus(head: .branch("main"), changes: .init(), lines: .init(), ahead: 0, behind: 0)
        ).changed {
            $0.otherLimits = LimitReadings(awaited: .answer)
            $0.activity = Activity(totals: ConversationTotals())
        },
        Scenario(
            "Not a git folder",
            #"{"workspace": {"current_dir": "/Users/you/Downloads"}, "pr": null}"#,
            git: nil
        ).changed { $0.nextStep = .open },
        Scenario(
            "Detached HEAD", #"{"pr": null}"#,
            git: GitStatus(head: .detached(commit: "3f9c2e1"), changes: someChanges, lines: someLines)),
        Scenario(
            "60-character branch",
            git: GitStatus(
                head: .branch("feature/APP-1234-rebuild-forecasts-rain-cards-for-dark-theme"), changes: someChanges,
                lines: someLines)),
        Scenario(
            "Merge conflict", #"{"pr": null}"#,
            git: GitStatus(
                head: .branch("main"), changes: .init(staged: 2, conflicts: 3), lines: someLines, ahead: 1, behind: 4)),
        Scenario(
            "Wide-character branch",
            git: GitStatus(head: .branch("機能/ログイン画面-リデザイン"), changes: someChanges, lines: someLines)),
        Scenario(
            "Worktree and agent",
            """
            {
              "worktree": {"name": "rain-cards"},
              "agent": {"name": "reviewer"},
              "pr": {"number": 142, "review_state": "draft"}
            }
            """,
            git: GitStatus(
                head: .branch("worktree-rain-cards"), changes: .init(staged: 1), lines: LineCount(added: 1))),
        Scenario("Malformed JSON", unreadable: #"{"model": {"display_name": "Op"#),
    ]
}
