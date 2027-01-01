import Foundation
import Testing

@testable import StatusLineKit

struct CostLedgerTests {
    /// The ledger began in November, so it covers all of this December day and all of its month.
    private var ledger = CostLedger(firstDay: .init(rawValue: 20_261_130))
    private let december20 = CostLedger.Day(rawValue: 20_261_220)
    private let december21 = CostLedger.Day(rawValue: 20_261_221)
    private let january1 = CostLedger.Day(rawValue: 20_270_101)

    /// Looks at a session that has been running since `start`, on a clock that counts seconds.
    private mutating func look(
        _ session: String = "a", since start: Double, at time: Double, cost: Double, on day: CostLedger.Day,
        _ period: CountPeriod = .session
    ) {
        ledger.record(
            .init(session: session, cost: cost, time: time, duration: time - start, period: period), on: day)
    }

    /// A new session, as Claude Code shows it before the first message.
    private mutating func begin(_ session: String = "a", at start: Double, on day: CostLedger.Day) {
        look(session, since: start, at: start, cost: 0, on: day)
    }

    @Test("Every account has a sum of its own, and all of them together are in the other one")
    func accounts() {
        var ledger = CostLedger(firstDay: december20, at: 0)
        let look = { (session: String, cost: Double, account: String?) in
            CostLedger.Look(session: session, cost: cost, time: 10, duration: 5, account: account)
        }
        for (session, account) in [("a", "key"), ("b", "login"), ("c", nil)] as [(String, String?)] {
            ledger.record(look(session, 1, account), on: december20)
            #expect(ledger.totals(on: december20, of: account) == .init(month: 0, monthBegins: .moment(0)))
        }
        ledger.record(look("a", 3, "key"), on: december20)
        ledger.record(look("b", 11, "login"), on: december20)
        ledger.record(look("c", 101, nil), on: december20)
        #expect(
            ledger.totals(on: december20, of: "key")
                == .init(month: 112, monthBegins: .moment(0), account: .init(cost: 2, begins: .moment(10), since: 10)))
        #expect(ledger.totals(on: december20, of: "login").account?.cost == 10)
        #expect(ledger.totals(on: december20, of: nil).account == nil)

        // What runs in the background is paid for by the account that it is for, once that has a session that costs.
        ledger.add(0.5, on: december21, for: "key")
        ledger.add(0.5, on: december21, for: "another")
        #expect(
            ledger.totals(on: december21, of: "key")
                == .init(
                    today: 1, month: 113, monthBegins: .day(december20),
                    account: .init(cost: 2.5, begins: .day(december20), since: 10)))
        #expect(ledger.totals(on: december21, of: "another").account == nil)

        // The next month begins for all of them.
        for cost in [3.0, 7] { ledger.record(look("a", cost, "key"), on: january1) }
        #expect(ledger.totals(on: january1, of: "key") == .init(today: 4, month: 4, account: .init(cost: 4)))
        #expect(ledger.totals(on: january1, of: "login").account == .init(cost: 0))
    }

    @Test("What a new session costs is counted from its beginning, and only once")
    mutating func newSession() {
        begin(at: 0, on: december20)
        look(since: 0, at: 900, cost: 4, on: december20)
        look(since: 0, at: 910, cost: 4, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 4, month: 4))
    }

    @Test("What a session had cost before anybody looked belongs to no day")
    mutating func sessionOlderThanTheLedger() {
        look(since: 0, at: 90_000, cost: 250, on: december20)
        look(since: 0, at: 90_010, cost: 251, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 1, month: 1))
    }

    @Test("A session that runs past midnight splits its cost between the two days")
    mutating func midnight() {
        begin(at: 0, on: december20)
        look(since: 0, at: 10, cost: 3, on: december20)
        look(since: 0, at: 20, cost: 5, on: december21)
        #expect(ledger.totals(on: december21) == .init(today: 2, month: 5))
    }

    @Test("A new day begins at zero before anything is spent, and so does a new month")
    mutating func newPeriods() {
        begin(at: 0, on: december20)
        look(since: 0, at: 10, cost: 3, on: december20)
        #expect(ledger.totals(on: december21) == .init(today: 0, month: 3))
        #expect(ledger.totals(on: january1) == .init(today: 0, month: 0))
    }

    @Test("Sessions side by side add up, and a look that arrives late changes nothing")
    mutating func severalSessions() {
        begin("a", at: 0, on: december20)
        begin("b", at: 5, on: december20)
        look("a", since: 0, at: 10, cost: 3, on: december20)
        look("b", since: 5, at: 11, cost: 1, on: december20)
        look("a", since: 0, at: 9, cost: 2, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 4, month: 4))
        look("a", since: 0, at: 12, cost: 3, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 4, month: 4))
    }

    @Test("A session that ended before the last day is forgotten, so the ledger does not grow for ever")
    mutating func endedSessions() throws {
        look("ended", since: 0, at: 10, cost: 3, on: december20)
        look("running", since: 90_000, at: 90_001, cost: 1, on: december21)
        look("running", since: 90_000, at: 990_000, cost: 1, on: january1)

        let saved = String(decoding: try JSONEncoder().encode(ledger), as: UTF8.self)
        #expect(saved.contains("running"))
        #expect(!saved.contains("ended"))
    }

    @Test("A look that shows nothing new leaves the ledger as it is, though starts are never measured the same twice")
    mutating func nothingNew() {
        look(since: 0, at: 10, cost: 0.1, on: december20)
        look(since: 0.2, at: 20, cost: 0.3, on: december20)
        let before = ledger
        look(since: -0.3, at: 30, cost: 0.3, on: december20)
        #expect(ledger == before)
    }

    @Test("A session that is resumed goes on from what it had cost, however short it was")
    mutating func resumedSession() {
        begin(at: 0, on: december20)
        look(since: 0, at: 40, cost: 3, on: december20)
        look(since: 7200, at: 7241, cost: 4, on: december20)
        look(since: 7200, at: 7300, cost: 5, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 5, month: 5))
    }

    @Test(
        "What is spent after a session was closed for about a minute counts once, however long each look takes",
        arguments: [57, 58, 59, 60, 61.0])
    mutating func closedForAMinute(seconds: Double) {
        begin(at: 0, on: december20)
        look(since: 0, at: 9000, cost: 100, on: december20)
        for step in 1...40 {
            // Between a tenth of a second and two seconds.
            let delay = 0.1 + 1.9 * Double(step * 7 % 10) / 10
            let time = 9000 + seconds + 10 * Double(step)
            look(since: seconds + delay, at: time + delay, cost: 100 + Double(step), on: december20)
        }
        #expect(ledger.totals(on: december20) == .init(today: 140, month: 140))
    }

    @Test("A session that was killed counts from zero when it is resumed, and both parts count")
    mutating func killedSession() {
        begin(at: 0, on: december20)
        look(since: 0, at: 40, cost: 3, on: december20)
        look(since: 0, at: 5000, cost: 9, on: december20)
        look(since: 7200, at: 7201, cost: 0, on: december20)
        look(since: 7200, at: 7300, cost: 2, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 11, month: 11))
    }

    @Test("After /login a count begins at zero, and what it says in its first minute was spent in that")
    mutating func login() {
        begin(at: 0, on: december20)
        look(since: 0, at: 5000, cost: 9, on: december20)
        // Its agents have gone on in the meantime, for some seconds and with one more login.
        for (start, cost) in [(5000.0, 0.3), (6000, 0.75)] {
            look(since: start, at: start + 9, cost: cost, on: december20, .since(start))
        }
        #expect(ledger.totals(on: december20) == .init(today: 10.05, month: 10.05))
        look(since: 6000, at: 6019, cost: 1.5, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 10.8, month: 10.8))
        // It is resumed, and goes on from there.
        for (time, cost) in [(81_000.0, 1.5), (81_010, 2)] { look(since: 80_000, at: time, cost: cost, on: december20) }
        #expect(ledger.totals(on: december20) == .init(today: 11.3, month: 11.3))
    }

    @Test("What a session goes back to when it was killed after a login was counted long ago, on whatever day")
    mutating func olderCountAfterLogin() {
        // It has gone on for days, from what was noted when it cost 50.
        look(since: 0, at: 500_000, cost: 500, on: december20)
        for day in [20_261_221, 20_261_222, 20_261_223] {
            look(since: 600_000, at: 610_000, cost: 7, on: .init(rawValue: day))
        }
        let later = CostLedger.Day(rawValue: 20_261_223)
        #expect(ledger.totals(on: later) == .init(today: 0, month: 0))
        look(since: 590_000, at: 620_000, cost: 50, on: later)
        #expect(ledger.totals(on: later) == .init(today: 0, month: 0))
        look(since: 590_000, at: 620_100, cost: 51, on: later)
        #expect(ledger.totals(on: later) == .init(today: 1, month: 1))
    }

    @Test("The same goes for what was noted before the ledger began, if somebody knows that it is older")
    mutating func olderCountThanTheLedger() {
        begin(at: 600_000, on: december20)
        look(since: 600_000, at: 610_000, cost: 7, on: december20)
        look(since: 0, at: 620_000, cost: 50, on: december20, .incomplete)
        #expect(ledger.totals(on: december20) == .init(today: 7, month: 7))
        look(since: 0, at: 620_010, cost: 52, on: december20, .incomplete)
        #expect(ledger.totals(on: december20) == .init(today: 9, month: 9))
    }

    @Test("Only what somebody sees within a minute after a login is new for certain, and only once")
    mutating func firstMinute() {
        begin(at: 0, on: december20)
        look(since: 0, at: 5000, cost: 9, on: december20)
        // Somebody looks again after a quick restart, and somebody else later than a minute after the login.
        look(since: 6000, at: 6061, cost: 3, on: december20, .since(6000))
        #expect(ledger.totals(on: december20) == .init(today: 9, month: 9))
        look(since: 7000, at: 7059, cost: 3, on: december20, .since(7000))
        look(since: 7000, at: 7069, cost: 3, on: december20, .since(7000))
        #expect(ledger.totals(on: december20) == .init(today: 12, month: 12))
    }

    @Test("A session that was killed can go on from what it had cost some time before, which is not new")
    mutating func olderCount() {
        begin(at: 0, on: december20)
        look(since: 0, at: 5000, cost: 9, on: december20)
        look(since: 4000, at: 7000, cost: 4, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 9, month: 9))
        look(since: 4000, at: 7010, cost: 5, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 10, month: 10))
    }

    @Test("A session open in two windows, each with a count of its own, is counted once in each")
    mutating func sameSessionTwice() {
        begin(at: 0, on: december20)
        look(since: 0, at: 10, cost: 5, on: december20)
        look(since: 3600, at: 3601, cost: 0, on: december20)
        look(since: 0, at: 3602, cost: 6, on: december20)
        look(since: 3600, at: 3603, cost: 1, on: december20)
        look(since: 0, at: 3604, cost: 6, on: december20)
        look(since: 3600, at: 3605, cost: 1, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 7, month: 7))
    }

    @Test("A session that comes back after days begins with what it had cost by then, however short it was")
    mutating func returningSession() {
        begin(at: 0, on: december20)
        look(since: 0, at: 10, cost: 5, on: december20)
        begin("b", at: 90_000, on: december21)
        look(since: 1_000_000, at: 1_000_011, cost: 5, on: january1)
        look(since: 1_000_000, at: 1_000_021, cost: 6, on: january1)
        #expect(ledger.totals(on: january1) == .init(today: 1, month: 1))
    }

    @Test("Sessions in two time zones are a day apart in the evening: each counts on its own day, and nothing is lost")
    mutating func twoTimeZones() {
        begin("a", at: 0, on: december20)
        look("a", since: 0, at: 10, cost: 3, on: december20)
        begin("b", at: 20, on: december21)
        look("a", since: 0, at: 30, cost: 4, on: december20)
        look("b", since: 20, at: 40, cost: 2, on: december21)
        look("a", since: 0, at: 50, cost: 5, on: december20)
        #expect(ledger.totals(on: december21) == .init(today: 2, month: 7))
        #expect(ledger.totals(on: december20) == .init(today: 5, month: 7))

        look("a", since: 0, at: 90_000, cost: 6, on: .init(rawValue: 20_261_222))
        #expect(ledger.totals(on: .init(rawValue: 20_261_222)) == .init(today: 1, month: 8))
    }

    @Test("On the last evening of a month and of a year, two time zones have a month each")
    mutating func endOfAMonth() {
        let december31 = CostLedger.Day(rawValue: 20_261_231)
        ledger.add(3, on: december20)
        for _ in 0..<3 {
            ledger.add(1, on: december31)
            ledger.add(2, on: january1)
        }
        #expect(ledger.totals(on: december31) == .init(today: 3, month: 6))
        #expect(ledger.totals(on: january1) == .init(today: 6, month: 6))
    }

    @Test(
        "A date that is wrong for a moment costs neither a total nor what is known of a session",
        arguments: [20_261_201, 20_261_219, 20_261_221, 20_261_231, 20_270_101, 20_270_301])
    mutating func wrongDate(wrong: Int) throws {
        ledger.add(100, on: .init(rawValue: 20_261_202))
        begin(at: 0, on: december20)
        look(since: 0, at: 1000, cost: 7, on: december20)
        begin("b", at: 1005, on: .init(rawValue: wrong))
        #expect(ledger.totals(on: .init(rawValue: wrong)).today == 0)
        look(since: 0, at: 1010, cost: 8, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 8, month: 108))
        // The other session has gone on all the time.
        look("b", since: 1005, at: 1020, cost: 1, on: december20)
        #expect(ledger.totals(on: december20) == .init(today: 9, month: 109))
        let next = CostLedger.Day(rawValue: 20_261_222)
        #expect(ledger.totals(on: next) == .init(today: 0, month: 109))
    }

    @Test("It remembers some of the days that it has left, and goes on from a file that says no more than the totals")
    mutating func size() throws {
        let file = #"{"firstDay": 20261130, "day": 20261220, "today": 3, "month": 9, "counts": []}"#
        ledger = try JSONDecoder().decode(CostLedger.self, from: Data(file.utf8))
        #expect(ledger.totals(on: december20) == .init(today: 3, month: 9))
        #expect(ledger.totals(on: december21) == .init(today: 0, month: 9))
        for day in 1...28 { for month in 1...12 { ledger.add(1, on: .init(rawValue: 20_270_000 + month * 100 + day)) } }
        #expect(try JSONEncoder().encode(ledger).count < 2000)
        #expect(ledger.totals(on: .init(rawValue: 20_271_228)) == .init(today: 1, month: 28))
    }

    @Test(
        "There is no total for the first day, and that of the first month says since when it counts",
        arguments: zip(
            [20_261_221, 20_261_222, 20_270_101],
            [
                CostLedger.Totals(), .init(today: 0, month: 0, monthBegins: .day(.init(rawValue: 20_261_221))),
                .init(today: 0, month: 0),
            ]))
    func firstPeriods(day: Int, expected: CostLedger.Totals) {
        let ledger = CostLedger(firstDay: december21)
        #expect(ledger.totals(on: .init(rawValue: day)) == expected)
    }

    @Test("On its first day, a ledger says since when it counts, if it knows")
    func firstDay() {
        var ledger = CostLedger(firstDay: december21, at: 1_797_900_000)
        ledger.add(3, on: december21)
        #expect(ledger.totals(on: december21) == .init(month: 3, monthBegins: .moment(1_797_900_000)))
        // Somebody in another time zone, where it is still the day before.
        #expect(ledger.totals(on: december20) == .init(month: 3, monthBegins: .moment(1_797_900_000)))
        #expect(
            ledger.totals(on: .init(rawValue: 20_261_222)) == .init(today: 0, month: 3, monthBegins: .day(december21)))
    }

    @Test func aDayIsTheOneOnTheCalendarOfTheUser() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let evening = Date(timeIntervalSince1970: 1_800_000_000)  // 8:00 AM on January 15 in UTC
        #expect(CostLedger.Day(evening, calendar: calendar).rawValue == 20_270_115)
        #expect(CostLedger.Day(evening - 3600, calendar: calendar).rawValue == 20_270_114)
    }
}
