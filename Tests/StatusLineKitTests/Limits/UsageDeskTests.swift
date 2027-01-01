import Foundation
import Testing

@testable import StatusLineKit

struct UsageDeskTests {
    private final class Asked {
        var times = 0
    }

    private let folder: TemporaryFolder
    private let asked = Asked()
    private let start = Scenario.now

    init() throws { folder = try TemporaryFolder() }

    private func desk(_ variable: String = "", account: String? = nil, openedAt: Date? = nil) -> UsageDesk {
        let cache = Cache(folder: folder.url)
        return UsageDesk(
            cache: cache, book: LimitBook(cache: cache, account: account, process: 7),
            signIn: SignIn(environment: [variable: "x"], helpers: []), openedAt: openedAt,
            ask: { [asked] in asked.times += 1 })
    }

    /// What a session knows at a minute that has had its last answer at another one.
    private func look(_ minute: Double, answeredAt: Double, _ variable: String = "") -> LimitReadings {
        desk(variable).readings(
            answeredAt: (start + answeredAt * 60).timeIntervalSince1970, now: start + minute * 60)
    }

    /// Lets Claude Code say how much of the 5-hour limit is used, which began an hour ago.
    private func update(_ minute: Double, _ percentage: Double, took: TimeInterval = 2, _ variable: String = "") {
        let reset = (start + 4 * 3600).formatted(.iso8601)
        update(
            minute, #"{"limits": [{"kind": "session", "percent": \#(percentage), "resets_at": "\#(reset)"}]}"#,
            took: took, variable)
    }

    private func update(_ minute: Double, _ limits: String, took: TimeInterval = 2, _ variable: String = "") {
        let output = Array(UsageReportTests.printed(limits).utf8)
        desk(variable).update(.finished(succeeded: true, output: output), took: took, now: start + minute * 60)
    }

    private func percentage(_ readings: LimitReadings) -> Double? {
        if case .open(let limit, _) = readings.known[.fiveHour] { limit.percentage } else { nil }
    }

    @Test("The first look has it asked, and until it has answered, it says that it is being looked up")
    func first() {
        #expect(look(0, answeredAt: 0) == LimitReadings(awaited: .usage))
        #expect(look(1, answeredAt: 0.5) == LimitReadings(awaited: .usage))
        #expect(asked.times == 1)
        update(1, 13)
        #expect(percentage(look(1, answeredAt: 0.5)) == 13)
        #expect(look(1, answeredAt: 0.5).updatedAt == (start + 60).timeIntervalSince1970)
    }

    @Test("It is asked again after ten minutes, and only when there has been an answer since")
    func again() {
        _ = look(0, answeredAt: 0)
        update(0, 13)
        _ = look(9.9, answeredAt: 4)
        _ = look(60, answeredAt: 0)
        #expect(asked.times == 1)
        // What it has said before counts until it has said something else.
        #expect(percentage(look(61, answeredAt: 4)) == 13)
        #expect(asked.times == 2)
        update(61, 20)
        #expect(percentage(look(62, answeredAt: 61.5)) == 20)
        #expect(asked.times == 2)
    }

    @Test(
        "It rests for thirty times as long as it has taken, and for ten minutes at least",
        arguments: [(2.0, 10.0), (20, 10), (40, 20), (90, 45), (600, 300)])
    func rest(took: TimeInterval, minutes: Double) {
        _ = look(0, answeredAt: 0)
        update(took / 60, 13, took: took)
        _ = look(minutes - 0.1, answeredAt: 3)
        #expect(asked.times == 1)
        #expect(!isStale(look(minutes, answeredAt: 3), at: minutes))
        #expect(asked.times == 2)
        // Nobody is warned of old numbers before the next look had the time to come.
        #expect(!isStale(look(max(29, minutes + 9), answeredAt: 3), at: max(29, minutes + 9)))
        #expect(isStale(look(max(41, minutes + 21), answeredAt: 3), at: max(41, minutes + 21)))
    }

    /// Whether it is worth a warning at a minute how old the numbers are.
    private func isStale(_ readings: LimitReadings, at minute: Double) -> Bool {
        (start + minute * 60).timeIntervalSince1970 - (readings.updatedAt ?? 0) >= readings.staleAfter
    }

    @Test("Where there are no limits it says so, and is asked once more after ten minutes and then every hour")
    func none() {
        let text = CommandResult.finished(succeeded: true, output: Array("Estimated cost: $0.55".utf8))
        for (times, minute) in [(1, 0.0), (2, 10), (3, 70), (4, 130)] {
            _ = look(minute, answeredAt: minute)
            #expect(asked.times == times)
            desk().update(text, took: 1, now: start + minute * 60)
            #expect(look(minute + 9.9, answeredAt: minute + 9) == LimitReadings())
            #expect(asked.times == times)
        }
        _ = look(189, answeredAt: 188)
        #expect(asked.times == 4)
    }

    @Test(
        "When it does not answer at all, the last ones still count, and what takes too long is not repeated soon",
        arguments: [
            (CommandResult.timedOut, 600.0, 300.0), (.timedOut, 54_000, 300), (.notStarted, 0, 10),
            (.finished(succeeded: false, output: []), 2, 10),
        ])
    func silence(result: CommandResult, took: TimeInterval, rest: Double) {
        _ = look(0, answeredAt: 0)
        desk().update(result, took: took, now: start)
        #expect(look(1, answeredAt: 0) == LimitReadings())
        update(1, 13)
        for _ in 1...3 { desk().update(result, took: took, now: start + 120) }
        #expect(percentage(look(3, answeredAt: 0)) == 13)
        _ = look(rest - 0.1, answeredAt: 3)
        #expect(asked.times == 1)
        _ = look(rest, answeredAt: 3)
        #expect(asked.times == 2)
    }

    @Test("After a login nobody shows the limits of the account before, and it is asked at once")
    func login() {
        _ = look(0, answeredAt: 0)
        update(0, 96, took: 120)
        let look = { (minute: Double) in
            desk().readings(
                answeredAt: start.timeIntervalSince1970, loggedInAt: (start + 300).timeIntervalSince1970,
                now: start + minute * 60)
        }
        #expect(look(5) == LimitReadings(awaited: .usage))
        #expect(look(6) == LimitReadings(awaited: .usage))
        #expect(asked.times == 2)
        update(6, 2)
        #expect(percentage(look(7)) == 2)
        // The clock was ahead at that time. Nobody asks at every look until it is that late again.
        for minute in [2.0, 2.1, 2.2] { #expect(percentage(look(minute)) == 2) }
        #expect(asked.times == 3)
    }

    @Test(
        "A window that was opened since then can have another account, so it has it asked with its first answer",
        arguments: [(2.0, 4.0), (120, 10)])
    func newWindow(took: TimeInterval, due: Double) {
        _ = look(0, answeredAt: 0)
        update(0, 96, took: took)
        let look = { (minute: Double, openedAt: Double) in
            desk(openedAt: start + openedAt * 60).readings(
                answeredAt: (start + 240).timeIntervalSince1970, now: start + minute * 60)
        }
        // One that was there before waits like all others.
        _ = look(due, -1)
        #expect(asked.times == 1)
        _ = look(due - 0.1, 3)
        #expect(asked.times == (due == 4 ? 2 : 1))
        #expect(percentage(look(due, 3)) == 96)
        #expect(asked.times == 2)
        // And it does so only once.
        _ = look(due + 1, 3)
        #expect(asked.times == 2)
    }

    @Test("When Claude Code cannot get them, it is asked again soon, and the last ones still count")
    func failure() {
        _ = look(0, answeredAt: 0)
        update(0, "null")
        #expect(look(9, answeredAt: 3) == LimitReadings())
        for minute in [10.0, 20, 30] {
            _ = look(minute, answeredAt: minute - 1)
            update(minute, minute == 10 ? #"{"limits": []}"# : "null")
        }
        #expect(asked.times == 4)
        update(40, 13)
        update(50, "null")
        #expect(percentage(look(50, answeredAt: 30)) == 13)
    }

    @Test("A login that may not see its limits is asked once an hour, and what was known still counts")
    func noPermission() {
        _ = look(0, answeredAt: 0)
        update(0, 13)
        for (times, minute) in [(2, 10.0), (3, 20), (4, 80), (5, 140)] {
            _ = look(minute, answeredAt: minute)
            #expect(asked.times == times)
            update(minute, "null")
            // Only the first time can have been a mishap.
            let next = minute == 10 ? 9.9 : 59.9
            #expect(percentage(look(minute + next, answeredAt: minute + 9)) == 13)
            #expect(asked.times == times)
        }
    }

    @Test("Once without a report can be a mishap, but after the second time the account has no limits any longer")
    func mishap() {
        let nothing = { (minute: Double) in
            desk().update(.finished(succeeded: true, output: []), took: 1, now: start + minute * 60)
        }
        _ = look(0, answeredAt: 0)
        update(0, 13)
        nothing(10)
        #expect(percentage(look(11, answeredAt: 0)) == 13)
        update(20, 14)
        nothing(30)
        #expect(percentage(look(31, answeredAt: 0)) == 14)
        nothing(40)
        #expect(look(41, answeredAt: 0) == LimitReadings())
        update(50, 15)
        #expect(percentage(look(51, answeredAt: 0)) == 15)
    }

    @Test("When nothing comes back, nobody waits for it forever, and it is asked again")
    func lost() {
        _ = look(0, answeredAt: 0)
        #expect(look(9.9, answeredAt: 0) == LimitReadings(awaited: .usage))
        #expect(look(10, answeredAt: 0) == LimitReadings())
        #expect(look(11, answeredAt: 1) == LimitReadings(awaited: .usage))
        #expect(asked.times == 2)
    }

    @Test("When the clock was wrong and is set back, nobody waits until it is that late again")
    func clockSetBack() {
        _ = look(1000, answeredAt: 1000)
        update(1000, 13)
        _ = look(0, answeredAt: 0)
        #expect(asked.times == 2)
        _ = look(1, answeredAt: 0)
        #expect(asked.times == 2)
    }

    @Test("Where nothing can be written down, nobody is asked, and the line does not say so either")
    func noPlace() throws {
        try folder.write("a file, and no folder", to: "cache")
        let cache = Cache(folder: folder.url.appending(path: "cache"))
        let desk = UsageDesk(
            cache: cache, book: LimitBook(cache: cache, process: 7), signIn: SignIn(environment: [:], helpers: []),
            ask: { [asked] in asked.times += 1 })
        #expect(desk.readings(answeredAt: start.timeIntervalSince1970, now: start) == LimitReadings())
        #expect(asked.times == 0)
    }

    @Test("All sessions that go the same way to Claude share it, and those that go another way have their own")
    func ways() {
        _ = look(0, answeredAt: 0)
        update(0, 13)
        #expect(look(1, answeredAt: 1, "CLAUDE_CODE_OAUTH_TOKEN") == LimitReadings(awaited: .usage))
        #expect(asked.times == 2)
        desk("CLAUDE_CODE_OAUTH_TOKEN").update(.finished(succeeded: true, output: []), took: 1, now: start)
        #expect(look(1, answeredAt: 1, "CLAUDE_CODE_OAUTH_TOKEN") == LimitReadings())
        #expect(percentage(look(1, answeredAt: 1)) == 13)
        #expect(asked.times == 2)
    }

    @Test("Somebody with two accounts side by side sees in each of them what belongs to it")
    func accounts() {
        _ = look(0, answeredAt: 0)
        update(0, 13)
        let other = desk(account: "/home/claude-work")
        #expect(other.readings(answeredAt: start.timeIntervalSince1970, now: start) == LimitReadings(awaited: .usage))
        #expect(asked.times == 2)
        other.update(.finished(succeeded: true, output: []), took: 1, now: start)
        #expect(percentage(look(1, answeredAt: 0)) == 13)
    }

    @Test("When another login in the same folder has limits as well, nobody takes its numbers for these")
    func otherLogin() throws {
        let json = """
            {
              "session_id": "max", "prompt_cache": {}, "cost": {"total_api_duration_ms": 5},
              "rate_limits": {"five_hour": {"used_percentage": 70, "resets_at": \(start.timeIntervalSince1970 + 7200)}}
            }
            """
        _ = desk().book.readings(for: try #require(StatusInput(json: Data(json.utf8))), now: start)
        _ = look(0, answeredAt: 0)
        update(0, 13)
        #expect(percentage(look(1, answeredAt: 0)) == 13)
    }

    @Test("The age of the numbers is that of the last look that told of any, also where there is only a spend limit")
    func age() {
        _ = look(0, answeredAt: 0)
        update(
            1,
            #"{"limits": [], "extra_usage": {"is_enabled": true, "monthly_limit": 5000, "used_credits": 1200, "currency": "USD"}}"#
        )
        update(20, "null")
        let readings = look(21, answeredAt: 0)
        #expect(readings.known == [.spend: .open(.init(percentage: 24, period: .monthly, dollars: 50), nil)])
        #expect(readings.updatedAt == (start + 60).timeIntervalSince1970)
        update(40, #"{"limits": []}"#)
        #expect(look(41, answeredAt: 0) == LimitReadings())
    }

    @Test("When a window has ended, nobody takes the old number for the new one")
    func ended() {
        _ = look(0, answeredAt: 0)
        update(0, 60)
        #expect(look(240, answeredAt: 0).known == [.fiveHour: .reset])
    }

    @Test("It adds to what is known of a limit, so that the last hour can count")
    func trend() throws {
        for (minute, percentage) in [(0.0, 10.0), (20, 20), (40, 30)] { update(minute, percentage) }
        guard case .open(_, let trend) = look(40, answeredAt: 0).known[.fiveHour] else {
            Issue.record("There is no such limit.")
            return
        }
        let growth = try #require(trend?.lately(now: (start + 2400).timeIntervalSince1970))
        #expect(growth == .init(rate: 20.0 / 2400, span: 2400))
        // A limit that was raised, or whose use was set back, counts from there.
        update(50, 5)
        #expect(percentage(look(50, answeredAt: 0)) == 5)
        // What is a little lower than before is only late.
        update(60, 40)
        update(65, 39)
        #expect(percentage(look(65, answeredAt: 0)) == 40)
    }
}
