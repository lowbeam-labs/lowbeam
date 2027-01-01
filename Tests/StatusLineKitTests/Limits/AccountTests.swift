import Foundation
import Testing

@testable import StatusLineKit

/// What is shown for every plan and every way to pay, with what Claude Code tells of it there:
/// https://code.claude.com/docs/en/statusline#available-data
struct AccountTests {
    private static let fiveHours = #""five_hour": {"used_percentage": 48, "resets_at": 1800007800}"#
    private static let week = #""seven_day": {"used_percentage": 41, "resets_at": 1800262800}"#

    /// Until February 1.
    private static func spend(_ percentage: Double, _ more: String = "") -> String {
        #""spend_limit": {"used_percentage": \#(percentage), "resets_at": 1801440000\#(more)}"#
    }

    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    /// What a session hears of its limits, when it has waited so many milliseconds for answers.
    private func input(_ limits: String?, answers: Int) throws -> StatusInput {
        let json = """
            {
              "session_id": "a", "cost": {"total_api_duration_ms": \(answers)},
              "prompt_cache": \(answers > 0 ? "{}" : "null"), "rate_limits": \(limits.map { "{\($0)}" } ?? "null")
            }
            """
        return try #require(StatusInput(json: Data(json.utf8)))
    }

    private func readings(for input: StatusInput) -> LimitReadings {
        LimitBook(cache: Cache(folder: folder.url), process: 7).readings(for: input, now: Scenario.now)
    }

    /// The left side of the lines about them.
    private func lines(_ limits: String?, answers: Int, columns: Int = 300) throws -> [String] {
        let input = try input(limits, answers: answers)
        let layout = StatusLayout(
            input: input, activity: Activity(), now: Scenario.now.timeIntervalSince1970, calendar: Scenario.calendar,
            limits: readings(for: input))
        return layout.usageLimits.map { line in
            var line = line
            line.right = []
            return line.line(columns: columns).text
        }
    }

    private static let inFull = [
        "⏳ 5-hour limit [████░░░░░░] 48% – on track for 84% based on your average usage since 5:10 AM, resets in 2h 10m "
            + "(10:10 AM)",
        "⏳ Weekly limit [████░░░░░░] 41% – on track for 72% based on your average usage since last Mon, resets in 3d 1h "
            + "(Mon 9:00 AM)",
    ]

    @Test(
        "Before the first answer nobody knows the limits, and after it they are those of the plan",
        arguments: [
            // Pro, Max and Ultra. Some accounts have only one of them.
            ([fiveHours, week], inFull), ([week], [inFull[1]]), ([fiveHours], [inFull[0]]),
            // All others, before anybody has asked /usage: Claude Code tells of none with an answer.
            ([], ["⏳ Limits       none reported – see /usage"]),
            // A company with a gateway of its own. What the limit comes to is told a little later.
            (
                [spend(63)], ["⏳ Spend limit  [██████░░░░] 63% – resets in 16d 16h (Feb 1)"]
            ),
            (
                [spend(63, #", "used_usd": 314.12, "limit_usd": 500, "period": "monthly""#)],
                [
                    "⏳ Spend limit  [██████░░░░] 63% of $500 – runs out in 8d 10h based on your average usage since Jan 1, "
                        + "resets in 16d 16h (Feb 1)"
                ]
            ),
            (
                [spend(104.6, #", "used_usd": 1308, "limit_usd": 1250.5, "period": "monthly""#)],
                ["⏳ Spend limit  [██████████] 104% of $1,250.50 – limit reached, resets in 16d 16h (Feb 1)"]
            ),
        ] as [([String], [String])])
    func plans(limits: [String], expected: [String]) throws {
        let limits = limits.isEmpty ? nil : limits.joined(separator: ", ")
        #expect(try lines(nil, answers: 0) == ["⏳ Limits       not known yet – the next answer will tell"])
        #expect(try lines(limits, answers: 900) == expected)
    }

    @Test(
        "Only the limits of a plan say that a session goes by one, and not those of a company",
        arguments: zip([nil, spend(63), week, fiveHours, "\(week), \(spend(63))"], [false, false, true, true, true]))
    func plan(limits: String?, expected: Bool) throws {
        #expect(readings(for: try input(limits, answers: 0)).isOnPlan == nil)
        #expect(readings(for: try input(limits, answers: 900)).isOnPlan == expected)
        // The limits of an idle session leave when their time has come, but it is still the same plan.
        #expect(readings(for: try input(nil, answers: 900)).isOnPlan == expected)
        #expect(readings(for: try input(nil, answers: 901)).isOnPlan == false)
    }

    @Test("Where there is little room, the number stays, and what else there is leaves")
    func narrow() throws {
        let monthly = Self.spend(63, #", "limit_usd": 500, "period": "monthly""#)
        #expect(
            try lines(monthly, answers: 9, columns: 66)
                == ["⏳ Spend limit  [██████░░░░] 63% of $500 – runs out in 8d 10h"])
        #expect(try lines(monthly, answers: 9, columns: 58) == ["⏳ Spend limit  [██████░░░░] 63% – runs out in 8d 10h"])
        #expect(try lines(nil, answers: 0, columns: 40) == ["⏳ Limits       not known yet"])
    }
}
