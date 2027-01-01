import Foundation
import Testing

@testable import StatusLineKit

struct LimitBookTests {
    private let temporary: TemporaryFolder
    private let book: LimitBook
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        temporary = try TemporaryFolder()
        book = LimitBook(cache: Cache(folder: temporary.url), process: 7)
    }

    /// What a session knows at an hour, when Claude Code reports these limits: how much is used, and at which hour each
    /// of them resets. `answers` is how long it has waited for them so far, in milliseconds. A session that was resumed
    /// goes on with that, but it has not had an answer yet.
    private func look(
        _ session: String? = "a", hour: Double, answers: Int = 1, isResumed: Bool = false,
        fiveHour: (used: Double, resets: Double)? = nil, weekly: (used: Double, resets: Double)? = nil,
        book: LimitBook? = nil
    ) throws -> LimitReadings {
        let limits = [("five_hour", fiveHour), ("seven_day", weekly)].compactMap { name, limit in
            limit.map { limit in
                let reset = start.timeIntervalSince1970 + limit.resets * 3600
                return #""\#(name)": {"used_percentage": \#(limit.used), "resets_at": \#(reset)}"#
            }
        }
        let json = """
            {
              \(session.map { #""session_id": "\#($0)","# } ?? "") "cost": {"total_api_duration_ms": \(answers)},
              "prompt_cache": \(answers == 0 || isResumed ? "null" : "{}"),
              "rate_limits": \(limits.isEmpty ? "null" : "{\(limits.joined(separator: ", "))}")
            }
            """
        let input = try #require(StatusInput(json: Data(json.utf8)))
        return (book ?? self.book).readings(for: input, now: start + hour * 3600)
    }

    private func percentage(_ kind: LimitKind, _ readings: LimitReadings) -> Double? {
        if case .open(let limit, _) = readings.known[kind] { limit.percentage } else { nil }
    }

    private func trend(_ readings: LimitReadings) -> LimitTrend? {
        if case .open(_, let trend) = readings.known[.sevenDay] { trend } else { nil }
    }

    @Test("Sessions add to one record, and each hears what the others know")
    func shared() throws {
        for session in ["a", "b"] { _ = try look(session, hour: 0, answers: 0) }
        _ = try look("a", hour: 0, weekly: (80, 50))
        _ = try look("b", hour: 1 / 3, weekly: (82, 50))
        let idle = try look("a", hour: 0.5, weekly: (80, 50))
        #expect(percentage(.sevenDay, idle) == 82)
        #expect(idle.awaited == nil)
        #expect(idle.isOnPlan == true)
        #expect(trend(idle)?.lately(now: start.timeIntervalSince1970 + 1800)?.rate == 2.0 / 1800)
    }

    @Test("The numbers are as old as the last answer that has told of them, in any session")
    func updated() throws {
        let hours = { (readings: LimitReadings) in readings.updatedAt.map { ($0 - start.timeIntervalSince1970) / 3600 }
        }
        #expect(hours(try look(hour: 0, answers: 0)) == nil)
        // What a session has at the first look can be old.
        #expect(hours(try look("old", hour: 0, weekly: (80, 50))) == nil)
        #expect(hours(try look(hour: 1, weekly: (80, 50))) == 1)
        #expect(hours(try look(hour: 2, weekly: (80, 50))) == 1)
        #expect(hours(try look(hour: 3, answers: 2, weekly: (80, 50))) == 3)
        #expect(hours(try look("old", hour: 4, weekly: (80, 50))) == 3)
        #expect(hours(try look("old", hour: 5, answers: 2, weekly: (81, 50))) == 5)
        #expect(hours(try look(hour: 6, answers: 2, weekly: (80, 50))) == 5)
    }

    @Test("Another limit, another account and the next window each have a record of their own")
    func separate() throws {
        _ = try look(hour: 0, weekly: (80, 50))
        let both = try look(hour: 0.1, fiveHour: (5, 4), weekly: (80, 50))
        #expect(percentage(.fiveHour, both) == 5)
        #expect(percentage(.sevenDay, try look("b", hour: 0.2, weekly: (30, 90))) == 30)
        #expect(percentage(.sevenDay, try look("b", hour: 0.3, weekly: (32, 90))) == 32)
        #expect(percentage(.sevenDay, try look("c", hour: 0.4, weekly: (31, 90))) == 32)
        #expect(percentage(.sevenDay, try look("a", hour: 0.5, weekly: (82, 50 + 1 / 3600))) == 82)
        #expect(percentage(.sevenDay, try look("d", hour: 0.6, weekly: (80, 50))) == 82)
        #expect(percentage(.sevenDay, try look("a", hour: 51, answers: 2, weekly: (1, 218))) == 1)
    }

    @Test("A limit whose window has ended says so until an answer tells of the next one")
    func reset() throws {
        _ = try look(hour: 0, fiveHour: (60, 4), weekly: (10, 50))
        let ended = try look(hour: 4.1, weekly: (10, 50))
        #expect(ended.known[.fiveHour] == .reset)
        #expect(percentage(.sevenDay, ended) == 10)
        #expect(try look(hour: 9, weekly: (10, 50)).known[.fiveHour] == .reset)
        // Claude Code has not dropped it yet.
        #expect(try look(hour: 4, fiveHour: (60, 4), weekly: (10, 50)).known[.fiveHour] == .reset)

        let next = try look(hour: 9.1, answers: 2, fiveHour: (1, 14), weekly: (11, 50))
        #expect(percentage(.fiveHour, next) == 1)
    }

    @Test("An answer that does not mention a limit means that it no longer applies, as after a change of the account")
    func anotherAccount() throws {
        _ = try look(hour: 0, fiveHour: (60, 4), weekly: (10, 50))
        #expect(try look(hour: 1, answers: 2, weekly: (0, 90)).known[.fiveHour] == nil)
        #expect(try look(hour: 5, answers: 2, weekly: (0, 90)).known[.fiveHour] == nil)
    }

    @Test("What one session has had says nothing about the limits of another one")
    func sessionsOfTheirOwn() throws {
        _ = try look("a", hour: 0, fiveHour: (60, 4), weekly: (10, 50))
        _ = try look("b", hour: 0, weekly: (10, 50))
        #expect(try look("b", hour: 5, weekly: (10, 50)).known[.fiveHour] == nil)
        #expect(try look("a", hour: 5, weekly: (10, 50)).known[.fiveHour] == .reset)
    }

    @Test("A session without an answer does not know the limits yet, and after one it knows whether there are any")
    func awaited() throws {
        #expect(try look("new", hour: 0, answers: 0) == LimitReadings(awaited: .answer))
        _ = try look("a", hour: 0, weekly: (10, 50))
        #expect(try look("new", hour: 1, answers: 0) == LimitReadings(awaited: .answer))
        // Whoever pays by use has none, and of those of some plans Claude Code says nothing.
        #expect(try look("new", hour: 2, answers: 9) == LimitReadings(isOnPlan: false))
        #expect(try look("new", hour: 3, answers: 9) == LimitReadings(isOnPlan: false))
        #expect(try look("newer", hour: 51, answers: 0) == LimitReadings(awaited: .answer))
        #expect(try look(nil, hour: 52, answers: 0) == LimitReadings())
    }

    @Test("Somebody else is only asked when an answer has told of no limits, and is told when that was")
    func others() throws {
        var asked: [Double] = []
        var logins: [Double?] = []
        let known = LimitReadings(known: [.sevenDay: .open(.init(percentage: 4), nil)])
        let look = { (session: String, hour: Double, answers: Int, limits: String) in
            let json = """
                {
                  "session_id": "\(session)", "cost": {"total_api_duration_ms": \(answers)},
                  "prompt_cache": \(answers == 0 ? "null" : "{}"), "rate_limits": \(limits)
                }
                """
            let input = try #require(StatusInput(json: Data(json.utf8)))
            return book.readings(for: input, now: start + hour * 3600) { answeredAt, loggedInAt in
                asked.append((answeredAt - start.timeIntervalSince1970) / 3600)
                logins.append(loggedInAt.map { ($0 - start.timeIntervalSince1970) / 3600 })
                return known
            }
        }
        #expect(try look("team", 0, 0, "null") == LimitReadings(awaited: .answer))
        #expect(asked.isEmpty)
        #expect(try look("team", 1, 9, "null") == LimitReadings(known: known.known, isOnPlan: false))
        #expect(try look("team", 2, 9, "null").known == known.known)
        #expect(try look("team", 3, 12, "null").known == known.known)
        #expect(asked == [1, 1, 3])
        // With /login, Claude Code counts the time for its answers anew.
        _ = try look("team", 3.5, 2, "null")
        _ = try look("team", 3.75, 6, "null")
        #expect(asked == [1, 1, 3, 3.5, 3.75])
        #expect(logins == [nil, nil, nil, 3.5, 3.5])
        let input = try #require(
            StatusInput(
                json: Data(#"{"session_id": "team", "prompt_cache": {}, "cost": {"total_api_duration_ms": 13}}"#.utf8)))
        #expect(
            book.readings(for: input, now: start + 4 * 3600) { _, _ in LimitReadings(awaited: .usage) }
                == LimitReadings(awaited: .usage, isOnPlan: false))

        asked = []
        let week = #"{"seven_day": {"used_percentage": 41, "resets_at": \#(start.timeIntervalSince1970 + 90_000)}}"#
        _ = try look("max", 0, 0, "null")
        #expect(percentage(.sevenDay, try look("max", 1, 9, week)) == 41)
        #expect(try look("max", 2, 9, "null").awaited == .answer)
        #expect(asked.isEmpty)
    }

    @Test(
        "A session that is resumed has not heard of its limits yet, however it counts, and who pays can be another one",
        arguments: [0, 7, 60])
    func resumed(answers: Int) throws {
        for session in ["a", "b"] { _ = try look(session, hour: 0, answers: 7, weekly: (10, 50)) }
        let next = LimitBook(cache: book.cache, process: 8)
        for (hour, answers) in [(1, 0), (1.1, answers)] {
            #expect(
                try look(hour: hour, answers: answers, isResumed: true, book: next) == LimitReadings(awaited: .answer))
        }
        #expect(
            try look("b", hour: 51, answers: answers, isResumed: true, book: next)
                == LimitReadings(known: [.sevenDay: .reset]))
        // Now there is an answer, and it tells of a limit, or of none.
        let answer = try look(hour: 1.2, answers: 70, weekly: (11, 50), book: next)
        #expect(percentage(.sevenDay, answer) == 11 && answer.isOnPlan == true)
        #expect(try look("b", hour: 51.1, answers: 70, book: next) == LimitReadings(isOnPlan: false))
    }

    @Test("Whoever sees an idle session for the first time cannot say whether it has never had a limit")
    func firstLook() throws {
        for hour in [0.0, 1] { #expect(try look(hour: hour, answers: 9) == LimitReadings(awaited: .answer)) }
        #expect(try look(hour: 2, answers: 10) == LimitReadings(isOnPlan: false))
    }

    @Test("Of two windows with the same session one can be idle, and its old number says nothing to anybody")
    func twoWindows() throws {
        let second = LimitBook(cache: book.cache, process: 8)
        let time = start.timeIntervalSince1970
        _ = try look(hour: 0, answers: 90, weekly: (60, 50))
        for step in 1...5 {
            let hour = Double(step) / 10
            for readings in [
                try look(hour: hour, answers: 40, weekly: (48, 50), book: second),
                try look(hour: hour, answers: 90, weekly: (60, 50)),
                try look("another", hour: hour, answers: 5, weekly: (60, 50)),
            ] {
                #expect(percentage(.sevenDay, readings) == 60)
                #expect(readings.updatedAt == nil)
            }
        }
        let answer = try look(hour: 1, answers: 41, weekly: (63, 50), book: second)
        #expect(percentage(.sevenDay, answer) == 63 && answer.updatedAt == time + 3600)
        let idle = try look(hour: 2, answers: 90, weekly: (60, 50))
        #expect(percentage(.sevenDay, idle) == 63 && idle.updatedAt == time + 3600)
        // Each has heard of the limits itself, whatever the other one does, and however often.
        #expect(try look(hour: 2.1, answers: 95).isOnPlan == false)
        #expect(try look(hour: 2.2, answers: 41, weekly: (63, 50), book: second).isOnPlan == true)
        #expect(try look(hour: 2.3, answers: 42, book: second).isOnPlan == false)
        for answers in 96...110 { _ = try look(hour: 2.4, answers: answers) }
        #expect(try look(hour: 2.5, answers: 42, book: second).isOnPlan == false)
    }

    @Test(
        "When the limit is raised or its use set back, the session that hears of it is believed, and idle ones follow")
    func setBack() throws {
        _ = try look("idle", hour: 0, weekly: (60, 50))
        _ = try look("a", hour: 0.1, weekly: (61, 50))
        #expect(percentage(.sevenDay, try look("a", hour: 0.2, answers: 2, weekly: (12, 50))) == 12)
        #expect(percentage(.sevenDay, try look("idle", hour: 0.3, weekly: (60, 50))) == 12)
        #expect(percentage(.sevenDay, try look("a", hour: 0.4, answers: 3, weekly: (13, 50))) == 13)
        #expect(percentage(.sevenDay, try look("idle", hour: 0.5, answers: 2, weekly: (14, 50))) == 14)
    }

    @Test("A session that has only begun is believed, too, but one that was already there may have an old number")
    func newcomers() throws {
        _ = try look("a", hour: 0, weekly: (60, 50))
        // It was not seen before, and it has had answers: nobody knows how old its number is.
        #expect(percentage(.sevenDay, try look("old", hour: 0.1, answers: 9, weekly: (20, 50))) == 60)
        let older = try look("older", hour: 0.2, answers: 9, weekly: (70, 50))
        #expect(percentage(.sevenDay, older) == 70)
        #expect(try #require(trend(older)).lately(now: start.timeIntervalSince1970 + 900) == nil)

        _ = try look("new", hour: 0.25, answers: 0)
        #expect(percentage(.sevenDay, try look("new", hour: 0.3, answers: 0, weekly: (68, 50))) == 70)
        _ = try look("newer", hour: 0.4, answers: 0)
        #expect(percentage(.sevenDay, try look("newer", hour: 0.5, answers: 0, weekly: (5, 50))) == 5)
        #expect(percentage(.sevenDay, try look("a", hour: 0.6, weekly: (60, 50))) == 5)
    }

    @Test("When its window has ended, an idle session knows the next one from the others, unless there are two of them")
    func nextWindow() throws {
        _ = try look("idle", hour: 0, fiveHour: (60, 4))
        #expect(try look("idle", hour: 5).known == [.fiveHour: .reset])
        _ = try look("b", hour: 5, fiveHour: (30, 9))
        #expect(percentage(.fiveHour, try look("idle", hour: 5.1)) == 30)
        #expect(percentage(.fiveHour, try look("idle", hour: 5.2, fiveHour: (60, 4))) == 30)
        // A window that began before the other one had ended belongs to another account.
        _ = try look("another account", hour: 5.3, fiveHour: (10, 8.5))
        #expect(percentage(.fiveHour, try look("idle", hour: 5.4)) == 30)
        _ = try look("a third one", hour: 5.5, fiveHour: (20, 9.4))
        #expect(try look("idle", hour: 5.6).known == [.fiveHour: .reset])
    }

    @Test("Another account that is used up is not taken for the next window")
    func windowOfAnotherAccount() throws {
        _ = try look("idle", hour: 0, fiveHour: (60, 4))
        _ = try look("b", hour: 3, fiveHour: (100, 7))
        #expect(try look("idle", hour: 5).known == [.fiveHour: .reset])
    }

    @Test("Accounts with a folder of settings each are kept apart, even if their limits reset at the same time")
    func folders() throws {
        let other = LimitBook(cache: book.cache, account: "/Users/you/.claude-work", process: 7)
        _ = try look("a", hour: 0, weekly: (85, 50))
        #expect(percentage(.sevenDay, try look("b", hour: 0.1, weekly: (12, 50), book: other)) == 12)
        #expect(percentage(.sevenDay, try look("a", hour: 0.2, answers: 2, weekly: (86, 50))) == 86)
        #expect(percentage(.sevenDay, try look("b", hour: 0.3, weekly: (12, 50), book: other)) == 12)
    }

    @Test("A small raise counts as well, when a new session hears of it")
    func smallRaise() throws {
        _ = try look("old", hour: 0, weekly: (100, 50))
        _ = try look("new", hour: 1, answers: 0)
        #expect(percentage(.sevenDay, try look("new", hour: 1.1, answers: 0, weekly: (91, 50))) == 91)
    }

    @Test("A session that goes on under another ID brings no old number back")
    func clearedSession() throws {
        _ = try look("idle", hour: 0, weekly: (100, 50))
        _ = try look("a", hour: 0, weekly: (100, 50))
        #expect(percentage(.sevenDay, try look("a", hour: 1, answers: 2, weekly: (20, 50))) == 20)
        for hour in [1.1, 1.2] {
            #expect(percentage(.sevenDay, try look("cleared", hour: hour, answers: 0, weekly: (100, 50))) == 20)
        }
    }

    @Test("After a raise, an old session whose answer is a little behind does not make the others forget")
    func behind() throws {
        for session in ["old", "a"] { _ = try look(session, hour: 0, weekly: (100, 50)) }
        _ = try look("a", hour: 1, answers: 2, weekly: (20, 50))
        for step in 1...13 {
            _ = try look("a", hour: 1 + Double(step) / 20, answers: 2 + step, weekly: (20 + Double(step), 50))
        }
        let old = try look("old", hour: 1.7, answers: 2, weekly: (32, 50))
        #expect(percentage(.sevenDay, old) == 33)
        #expect(trend(old)?.lately(now: start.timeIntervalSince1970 + 1.7 * 3600) != nil)
    }

    @Test("Two answers in the wrong order are no reason to begin anew")
    func disorder() throws {
        _ = try look(hour: 0, weekly: (60, 50))
        #expect(percentage(.sevenDay, try look(hour: 0.1, answers: 2, weekly: (58, 50))) == 60)
        #expect(percentage(.sevenDay, try look(hour: 0.2, answers: 3, weekly: (61, 50))) == 61)
    }

    @Test("What another session has overwritten at the same moment is there again after the next look")
    func overwritten() throws {
        _ = try look(hour: 0, weekly: (60, 50))
        let before: [LimitTrend]? = book.cache.value(for: "limit\nseven_day")
        _ = try look(hour: 0.1, answers: 2, weekly: (61, 50))
        book.cache.store(before, for: "limit\nseven_day")
        #expect(percentage(.sevenDay, try look(hour: 0.2, answers: 2, weekly: (61, 50))) == 61)
    }

    @Test("A window that has ended is not kept, or the record would grow forever")
    func endedWindows() throws {
        for hour in stride(from: 0.0, to: 50, by: 5) {
            _ = try look(hour: hour, answers: Int(hour) + 1, fiveHour: (10, hour + 5))
        }
        let trends: [LimitTrend]? = book.cache.value(for: "limit\nfive_hour")
        #expect(trends?.count == 1)
    }

    @Test("Without a session, a reset time or a place to write, it says what it hears")
    func withoutMemory() throws {
        #expect(percentage(.sevenDay, try look(nil, hour: 0, weekly: (10, 50))) == 10)
        #expect(try look(nil, hour: 51) == LimitReadings())
        let nowhere = LimitBook(cache: Cache(folder: URL(filePath: "/dev/null/cache")), process: 7)
        #expect(percentage(.sevenDay, try look(hour: 0, weekly: (10, 50), book: nowhere)) == 10)
        let input = try #require(
            StatusInput(json: Data(#"{"rate_limits": {"seven_day": {"used_percentage": 41}}}"#.utf8)))
        #expect(
            book.readings(for: input, now: start).known == [.sevenDay: .open(.init(percentage: 41, resetsAt: nil), nil)]
        )
    }
}
