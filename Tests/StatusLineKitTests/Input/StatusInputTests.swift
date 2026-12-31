import Foundation
import Testing

@testable import StatusLineKit

struct StatusInputTests {
    private func input(_ json: String) throws -> StatusInput {
        try #require(StatusInput(json: Data(json.utf8)))
    }

    @Test("Reads the documented fields where the documentation puts them")
    func documentedFields() throws {
        let input = try input(
            """
            {
              "cwd": "/current/working/directory", "session_id": "abc123", "session_name": "my-session",
              "model": {"id": "claude-opus-5-5", "display_name": "Opus"},
              "workspace": {
                "current_dir": "/current/working/directory", "project_dir": "/original/project/directory",
                "added_dirs": [], "git_worktree": "feature-xyz",
                "repo": {"host": "github.com", "owner": "anthropics", "name": "claude-code"}
              },
              "cost": {
                "total_cost_usd": 0.01234, "total_duration_ms": 45000, "total_api_duration_ms": 2300,
                "total_lines_added": 156, "total_lines_removed": 23
              },
              "context_window": {
                "used_percentage": 8, "remaining_percentage": 92, "total_input_tokens": 15500, "context_window_size": 200000
              },
              "prompt_cache": {
                "warm": false, "caching_observed": true, "ttl": "1h", "hit_ratio": 0.94, "cache_write_tokens": 1200
              },
              "effort": {"level": "high"},
              "rate_limits": {
                "five_hour": {"used_percentage": 23.5, "resets_at": 1738425600},
                "seven_day": {"used_percentage": 41.2, "resets_at": 1738857600}
              },
              "agent": {"name": "security-reviewer"},
              "pr": {
                "number": 1234, "url": "https://github.com/anthropics/claude-code/pull/1234", "review_state": "pending"
              }
            }
            """)

        #expect(input.session == "abc123")
        #expect(input.sessionName == "my-session")
        #expect(input.directory == "/current/working/directory")
        #expect(input.start == "/original/project/directory")
        #expect(input.repository?.name == "claude-code")
        #expect(input.repository?.link?.address == "https://github.com/anthropics/claude-code")
        #expect(input.worktree == "feature-xyz")
        #expect(input.pullRequest?.number == 1234)
        #expect(input.pullRequest?.review == .pending)
        #expect(input.pullRequest?.link?.address == "https://github.com/anthropics/claude-code/pull/1234")
        #expect(input.agent == "security-reviewer")
        #expect(input.model == "Opus")
        #expect(input.modelID == "claude-opus-5-5")
        #expect(input.effort == "high")
        #expect(input.contextPercentage == 8)
        #expect(input.contextTokens == 15_500)
        #expect(input.modelWindow == 200_000)
        #expect(
            input.limits == [
                .fiveHour: .init(percentage: 23.5, resetsAt: 1_738_425_600),
                .sevenDay: .init(percentage: 41.2, resetsAt: 1_738_857_600),
            ])
        #expect(input.hasAnswer)
        #expect(input.answerTime == 2300)
        #expect(input.isCacheCold)
        #expect(input.cache == CacheUse(hitRatio: 0.94, written: 1200, isLongLived: true))
        #expect(input.cost == 0.01234)
        #expect(input.duration == 45)
        #expect(input.lines == LineCount(added: 156, removed: 23))
    }

    @Test("A field that is null, missing or of another type hides itself and nothing else")
    func surprisesStayLocal() throws {
        let input = try input(
            """
            {
              "model": "Opus", "effort": {"level": 3}, "agent": null, "pr": {"number": "142"},
              "workspace": {"current_dir": "/work", "repo": {"host": "github.com"}},
              "context_window": {"used_percentage": true, "total_input_tokens": 1e300, "context_window_size": "1M"},
              "rate_limits": {
                "five_hour": {"used_percentage": "62"}, "seven_day": {"used_percentage": 41, "resets_at": null}
              },
              "prompt_cache": {"warm": 0, "caching_observed": 1},
              "cost": {"total_cost_usd": -1, "total_duration_ms": 60000}
            }
            """)

        #expect(input.model == nil)
        #expect(input.effort == nil)
        #expect(input.agent == nil)
        #expect(input.pullRequest == nil)
        #expect(input.repository == nil)
        #expect(input.contextPercentage == nil)
        #expect(!input.isCacheCold)
        #expect(input.answerTime == 0)
        #expect(input.cost == nil)
        #expect(input.contextTokens == nil)
        #expect(input.modelWindow == nil)
        #expect(input.directory == "/work")
        #expect(input.limits == [.sevenDay: .init(percentage: 41, resetsAt: nil)])
        #expect(input.duration == 60)
    }

    @Test(
        "Nothing that is counted comes near a trillion, and what does is no number",
        arguments: zip(["999999999999", "1e12", "1e300", "7.9"], [999_999_999_999, nil, nil, 7]))
    func impossibleCount(number: String, expected: Int?) throws {
        #expect(try input(#"{"context_window": {"total_input_tokens": \#(number)}}"#).contextTokens == expected)
    }

    @Test("A spend limit says how long it is, as soon as Claude Code has asked for that")
    func spendLimit() throws {
        let input = { (fields: String) in
            try self.input(#"{"rate_limits": {"spend_limit": {"used_percentage": 104.5, "resets_at": 9\#(fields)}}}"#)
        }
        #expect(try input("").limits == [.spend: .init(percentage: 104.5, resetsAt: 9)])
        #expect(
            try input(#", "period": "monthly", "used_usd": 1, "limit_usd": 2"#).limits
                == [.spend: .init(percentage: 104.5, resetsAt: 9, period: .monthly, dollars: 2)])
        #expect(try input(#", "period": "yearly""#).limits == [.spend: .init(percentage: 104.5, resetsAt: 9)])
        #expect(try !self.input("{}").hasAnswer)
    }

    @Test(
        "The cache is cold only when caching was seen to work and it is not warm",
        arguments: zip(
            [
                #"{"warm": false, "caching_observed": true}"#, #"{"warm": true, "caching_observed": true}"#,
                #"{"warm": false, "caching_observed": false}"#, #"{"warm": false}"#, #"{"caching_observed": true}"#,
                "null",
            ], [true, false, false, false, false, false]))
    func coldCache(cache: String, isCold: Bool) throws {
        #expect(try input(#"{"prompt_cache": \#(cache)}"#).isCacheCold == isCold)
    }

    @Test(
        "How well the cache works is known once it was seen to work",
        arguments: zip(
            [
                #"{"caching_observed": true, "hit_ratio": 0.5, "ttl": "5m"}"#,
                #"{"caching_observed": true, "hit_ratio": 1.5, "cache_write_tokens": 7}"#,
                #"{"caching_observed": false, "hit_ratio": 0.5}"#, #"{"caching_observed": true, "hit_ratio": null}"#,
                "null",
            ],
            [
                CacheUse(hitRatio: 0.5, written: 0, isLongLived: false),
                CacheUse(hitRatio: 1, written: 7, isLongLived: false), nil, nil, nil,
            ]))
    func cacheUse(cache: String, expected: CacheUse?) throws {
        #expect(try input(#"{"prompt_cache": \#(cache)}"#).cache == expected)
    }

    @Test("Anything but a JSON object is unreadable", arguments: ["[]", #"{"model": "#])
    func unreadable(text: String) {
        #expect(StatusInput(json: Data(text.utf8)) == nil)
    }
}
