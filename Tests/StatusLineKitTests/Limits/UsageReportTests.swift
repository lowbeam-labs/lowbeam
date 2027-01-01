import Foundation
import Testing

@testable import StatusLineKit

struct UsageReportTests {
    /// What Claude Code prints for it, with this in the place of the limits.
    static func printed(_ limits: String) -> String {
        """
        {"type": "system", "subtype": "init", "slash_commands": ["usage"]}
        {"type": "assistant", "usage_report": {"session": {"total_cost_usd": 0}, "rate_limits": \(limits)}}
        {"type": "result", "subtype": "success", "total_cost_usd": 0}

        """
    }

    private func limits(_ text: String) throws -> [LimitKind: StatusInput.Limit]? {
        try #require(UsageReport(printed: Data(Self.printed(text).utf8))).limits
    }

    /// What a company has allowed beyond the plan.
    private func spend(_ credits: String) throws -> StatusInput.Limit? {
        let limits = try limits(#"{"limits": [], "extra_usage": \#(credits)}"#)
        #expect(Set((limits ?? [:]).keys).isSubset(of: [.spend]))
        return limits?[.spend]
    }

    @Test("The limits of a plan are read by their kind, and those of a single model or an unknown kind are left out")
    func plan() throws {
        let rows = """
            {"limits": [
              {"kind": "session", "percent": 13, "resets_at": "2027-01-15T10:10:00+00:00", "scope": null},
              {"kind": "weekly_all", "percent": 4.5, "resets_at": "2027-01-18T09:00:00.25+00:00", "scope": null},
              {"kind": "weekly_scoped", "percent": 90, "resets_at": "2027-01-18T09:00:00+00:00",
               "scope": {"model": {"display_name": "Fable"}}},
              {"kind": "of_another_year", "percent": 99, "resets_at": null}, {"kind": "session"}, 7
            ]}
            """
        #expect(
            try limits(rows.replacing("\n", with: "")) == [
                .fiveHour: .init(percentage: 13, resetsAt: 1_800_007_800),
                .sevenDay: .init(percentage: 4.5, resetsAt: 1_800_262_800.25),
            ])
    }

    @Test("A window that has not begun has no end")
    func unused() throws {
        #expect(
            try limits(#"{"limits": [{"kind": "session", "percent": 0, "resets_at": null}]}"#)
                == [.fiveHour: .init(percentage: 0)])
    }

    @Test(
        "A number that cannot be right counts as none, and the others stay", arguments: ["1e6", "1e300", "-1", "true"])
    func gigantic(number: String) throws {
        let week = #"{"kind": "weekly_all", "percent": 4}"#
        #expect(
            try limits(#"{"limits": [{"kind": "session", "percent": \#(number)}, \#(week)]}"#)
                == [.sevenDay: .init(percentage: 4)])
        let credits = #"{"is_enabled": true, "monthly_limit": 5000, "used_credits": "#
        #expect(try limits(#"{"limits": [], "extra_usage": \#(credits)1e300}}"#) == [:])
        #expect(
            try limits(
                #"{"limits": [], "extra_usage": {"is_enabled": true, "monthly_limit": 1e300, "used_credits": 5}}"#)
                == [:])
    }

    @Test("It makes a difference whether there are no limits, or Claude Code could not get them")
    func noLimits() throws {
        #expect(try limits(#"{"limits": []}"#) == [:])
        for failed in ["null", "{}", #"{"limits": null}"#, #"{"limits": null, "extra_usage": null}"#] {
            #expect(try limits(failed) == nil)
        }
    }

    @Test(
        "Whoever pays by use or goes by a key gets a text without a report",
        arguments: [
            "", "Not signed in", #"{"type": "assistant", "message": {"content": [{"text": "Estimated cost: $0.55"}]}}"#,
            #"{"usage_report": "nothing"}"#,
        ])
    func noReport(output: String) {
        #expect(UsageReport(printed: Data(output.utf8)) == nil)
    }

    @Test("What a company lets somebody spend counts from the first cent, and still does when all of it is spent")
    func credits() throws {
        let credits = { (isOn: Bool, used: String, more: String) in
            #"{"is_enabled": \#(isOn), "monthly_limit": 50000, "used_credits": \#(used)\#(more)}"#
        }
        let dollars = #", "currency": "USD""#
        #expect(
            try spend(credits(true, "31500", dollars)) == .init(percentage: 63, period: .monthly, dollars: 500))
        #expect(
            try spend(credits(false, "50000", dollars)) == .init(percentage: 100, period: .monthly, dollars: 500))
        // Turned off before the end of it, not used yet, or without a limit of one's own.
        #expect(try spend(credits(false, "49999", dollars)) == nil)
        #expect(try spend(credits(true, "0", dollars)) == nil)
        #expect(try spend(credits(true, "null", dollars)) == nil)
        for limit in ["null", "0"] {
            #expect(try spend(#"{"is_enabled": true, "monthly_limit": \#(limit), "used_credits": 5}"#) == nil)
        }
        // The line shows dollars, and no other money.
        for currency in [#", "currency": "EUR""#, #", "currency": null"#, ""] {
            #expect(try spend(credits(true, "31500", currency)) == .init(percentage: 63, period: .monthly))
        }
        // Nobody has to know the limits of the plan for that.
        #expect(
            try limits(#"{"limits": null, "extra_usage": \#(credits(true, "5000", dollars))}"#)
                == [.spend: .init(percentage: 10, period: .monthly, dollars: 500)])
    }

    @Test("It is asked for in a way that can neither change anything nor cost anything")
    func command() {
        let command = UsageReport.command(settings: ["apiKeyHelper": "x"])
        #expect(
            Set(command.arguments).isSuperset(of: [
                "claude", "--print", "--restricted", "--strict-mcp-config", "--no-session-persistence", "--verbose",
            ]))
        #expect(command.value(of: "--tools") == "")
        #expect(command.value(of: "--output-format") == "stream-json")
        #expect(command.value(of: "--settings") == #"{"apiKeyHelper":"x"}"#)
        // With this one, Claude Code would not know /usage either.
        #expect(!command.arguments.contains("--disable-slash-commands"))
        #expect(UsageReport.question == "/usage")
    }
}
