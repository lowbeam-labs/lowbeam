import Foundation
import Testing

@testable import StatusLineKit

struct ScheduleTests {
    private static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private static func time(_ text: String) -> Double {
        let formatter = DateFormatter()
        (formatter.locale, formatter.calendar, formatter.timeZone) = (
            .init(identifier: "en_US_POSIX"), calendar, calendar.timeZone
        )
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text.count == 16 ? text + ":00" : text)!.timeIntervalSince1970
    }

    private func round(
        _ expression: String, after time: String, first: String? = nil, isRecurring: Bool = true
    ) -> Schedule.Round? {
        // The last round of one that comes only once was the only one.
        Schedule(expression: expression, isRecurring: isRecurring).next(
            after: .init(first: first.map(Self.time), last: isRecurring ? Self.time(time) : nil), or: Self.time(time),
            calendar: Self.calendar)
    }

    @Test(
        "The next round is the first moment that all fields name, in the time zone of the Mac",
        arguments: zip(
            [
                // January 15, 2027 is a Friday.
                ("*/5 * * * *", "2027-01-15 08:02"), ("*/5 * * * *", "2027-01-15 08:05"),
                ("0 * * * *", "2027-01-15 08:00:30"),
                ("7 * * * *", "2027-01-15 08:02"), ("0 9 * * *", "2027-01-15 09:30"),
                ("0 9 * * 1-5", "2027-01-15 09:30"),
                ("30 14 15 1 *", "2027-01-15 08:00"), ("0 0 1 * *", "2027-01-15 08:00"),
                ("1,15,30 8,20 * * *", "2027-01-15 08:30"),
                ("0 9 * * 0", "2027-01-15 08:00"), ("0 9 * * 7", "2027-01-15 08:00"), ("0 9 * * 6", "2027-01-15 08:00"),
                ("10-40/15 * * * *", "2027-01-15 08:26"), ("59 23 31 12 *", "2026-12-31 08:00"),
                // Either is enough when both are restricted, and both count when one is a star with a step.
                ("0 9 20 * 6", "2027-01-15 10:00"), ("0 9 17 * 1", "2027-01-15 10:00"),
                ("0 9 */2 * 1", "2027-01-15 10:00"),
                // The night in which the clock skips an hour.
                ("30 2 * * *", "2027-03-14 00:10"), ("50,19 * * * *", "2027-03-14 01:51"),
                ("0 3 * * *", "2027-03-14 00:10"),
            ],
            [
                "2027-01-15 08:05", "2027-01-15 08:10", "2027-01-15 09:00", "2027-01-15 08:07", "2027-01-16 09:00",
                "2027-01-18 09:00", "2027-01-15 14:30", "2027-02-01 00:00", "2027-01-15 20:01", "2027-01-17 09:00",
                "2027-01-17 09:00", "2027-01-16 09:00", "2027-01-15 08:40", "2026-12-31 23:59", "2027-01-16 09:00",
                "2027-01-17 09:00", "2027-01-25 09:00", "2027-03-15 02:30", "2027-03-14 03:19", "2027-03-14 03:00",
            ]))
    func next(schedule: (expression: String, after: String), expected: String) {
        #expect(
            round(schedule.expression, after: schedule.after, isRecurring: false)
                == .init(time: Self.time(expected), delay: 0))
    }

    @Test("In the night in which an hour comes twice, no round goes back in time")
    func repeatedHour() throws {
        var time = Self.time("2027-11-07 00:55")
        for _ in 1...20 {
            let schedule = Schedule(expression: "*/10 * * * *", isRecurring: false)
            let next = try #require(schedule.next(after: .init(), or: time, calendar: Self.calendar)?.time)
            #expect(next - time == (time == Self.time("2027-11-07 00:55") ? 300 : 600))
            time = next
        }
    }

    @Test("What runs every five minutes begins so long after the last time, whatever the clock says")
    func everyFiveMinutes() {
        for start in ["2027-01-15 08:02:10", "2027-01-15 08:06:55"] {
            for first in [nil, "2027-01-15 08:06:55"] {
                #expect(
                    round("*/5 * * * *", after: start, first: first) == .init(time: Self.time(start) + 285, delay: 0))
            }
        }
    }

    /// As recorded in a session with four schedules, which was closed at 12:21:55 and taken up again at 12:22:01.
    @Test("When a session is taken up again, what is only late still comes, and what was missed does not")
    func resumed() {
        let next = { (expression: String, first: String?, last: String?, resumed: String) in
            Schedule(expression: expression, isRecurring: true).next(
                after: .init(first: first.map(Self.time), last: last.map(Self.time), resumed: Self.time(resumed)),
                or: Self.time("2026-12-22 12:20:13"), calendar: Self.calendar)
        }
        let (day, start) = ("2026-12-22 ", "2026-12-22 12:22:01")
        let at = { (time: String) in Schedule.Round(time: Self.time(day + time)) }
        #expect(next("*/2 * * * *", day + "12:22:29", nil, start) == at("12:22:29"))
        #expect(next("*/2 * * * *", day + "12:20:29", day + "12:20:34", start) == at("12:22:29"))
        #expect(next("*/2 * * * *", day + "10:00:29", day + "10:00:34", start) == at("12:24:29"))
        #expect(next("*/2 * * * *", day + "10:00:29", nil, start) == at("12:24:29"))
        #expect(next("*/2 * * * *", day + "12:20:29", day + "12:22:35", start) == at("12:24:29"))
        // This one begins anew with the program.
        #expect(next("*/5 * * * *", day + "12:24:59", nil, day + "12:19:00") == at("12:24:59"))
        #expect(next("*/5 * * * *", day + "12:24:59", nil, start) == at("12:26:46"))
        #expect(next("*/5 * * * *", day + "12:24:59", day + "12:26:51", start) == at("12:31:36"))
        // Where nobody knows how late it is, it can still come.
        #expect(next("*/2 * * * *", nil, nil, start) == .init(time: Self.time(day + "12:22:00"), delay: 60))
        #expect(next("*/2 * * * *", nil, nil, day + "12:23:00") == .init(time: Self.time(day + "12:24:00"), delay: 60))
    }

    @Test(
        "With equal gaps, each round is as late as the first one, for which Claude Code has said the time",
        arguments: zip(
            [
                // As recorded: a schedule for every three minutes was made at 11:05:10.
                ("*/3 * * * *", "2026-12-22 11:06:50", "2026-12-22 11:06:50"),
                ("*/20 * * * *", "2027-01-15 10:02:46", "2027-01-15 10:02:46"),
                ("*/20 * * * *", "2027-01-15 10:02:46", "2027-01-15 10:07:00"),
                ("0 * * * *", "2027-01-15 10:30:00", "2027-01-15 11:30:01"),
                ("0 9 * * *", "2027-01-15 09:12:00", "2027-01-18 09:12:00"),
                ("*/10 * * * *", "2027-01-15 08:10:00", "2027-01-15 08:10:00"),
            ],
            [
                "2026-12-22 11:09:50", "2027-01-15 10:22:46", "2027-01-15 10:22:46", "2027-01-15 12:30:00",
                "2027-01-19 09:12:00", "2027-01-15 08:20:00",
            ]))
    func knownDelay(schedule: (expression: String, first: String, after: String), expected: String) {
        #expect(
            round(schedule.expression, after: schedule.after, first: schedule.first)
                == .init(time: Self.time(expected), delay: 0))
    }

    @Test(
        "The times of a schedule are evenly spaced on the dial of an hour or a day, or once a week",
        arguments: zip(
            [
                "* * * * *", "*/20 * * * *", "7,37 * * * *", "0 * * * *", "30 */6 * * *", "0 3,15 * * *", "0 9 * * *",
                "0 9 * * 1", "0 9 * * 0,7", "0 9 * * 0-7", "*/7 * * * *", "0,15 * * * *", "0-48/6 * * * *",
                "0,30 9 * * *", "0 9,17 * * *", "0 9-17 * * *", "0 9 * * 1-5", "0 9 1 * *", "0 9 * 6 *", "0,30 9 * * 1",
            ],
            [
                true, true, true, true, true, true, true, true, true, true, false, false, false, false, false, false,
                false, false, false, false,
            ]))
    func evenlySpaced(expression: String, expected: Bool) {
        #expect(CronTimes(expression, calendar: Self.calendar)?.areEvenlySpaced == expected)
    }

    @Test("Where the first one says nothing about the others, a round is as late as it can be")
    func unknownDelay() {
        // The gaps are not equal.
        #expect(
            round("0,15 * * * *", after: "2027-01-15 10:02", first: "2027-01-15 10:02")
                == .init(time: Self.time("2027-01-15 10:15"), delay: 1350))
        // The next ones are, but not all of them.
        #expect(
            round("0-30/10 * * * *", after: "2027-01-15 10:42", first: "2027-01-15 10:42")
                == .init(time: Self.time("2027-01-15 11:00"), delay: 300))
        // It is too far away from any time of the schedule.
        #expect(
            round("0 9 * * *", after: "2027-01-15 09:40", first: "2027-01-15 09:40")
                == .init(time: Self.time("2027-01-16 09:00"), delay: 1800))
    }

    @Test(
        "A round can be late by half of the time to the next one, and by half an hour at most",
        arguments: zip(
            ["*/10 * * * *", "*/30 * * * *", "0 * * * *", "0 9 * * *", "0,15 * * * *", "0 0 29 1 *"],
            [300, 900, 1800, 1800, 450, 1800.0]))
    func delay(expression: String, expected: Double) {
        #expect(round(expression, after: "2027-01-15 08:50")?.delay == expected)
        #expect(round(expression, after: "2027-01-15 08:50", isRecurring: false)?.delay == 0)
    }

    @Test(
        "What nobody can read has no time, and neither has what is too far away",
        arguments: [
            "", "* * * *", "* * * * * *", "60 * * * *", "* 24 * * *", "* * 0 * *", "* * * 13 *", "* * * * 8",
            "x * * * *",
            "5-1 * * * *", "10-60 * * * *", "*/0 * * * *", "*/x * * * *", "1/5 * * * *", "1-2-3 * * * *",
            "1-10/2/2 * * * *", ", * * * *", "1, * * * *",
            "- * * * *", "@daily", "* * * * MON", "0 0 1 6 *", "0 0 30 2 *", "-5 * * * *", "*5 * * * *",
        ])
    func unreadable(expression: String) {
        #expect(round(expression, after: "2027-01-15 08:00") == nil)
    }
}
