import Foundation
import Testing

@testable import StatusLineKit

struct ReadingTests {
    @Test(arguments: zip([0, 0.9, 58.6, 99.99, 100, 1e300], [0, 0, 58, 99, 100, 999]))
    func percentage(value: Double, expected: Int) {
        #expect(Reading.percentage(value) == expected)
    }

    @Test(
        arguments: zip(
            [-5, 59, 60, 3599, 3600, 3900, 86_399, 86_400, 183_600, 1e300],
            ["<1m", "<1m", "1m", "59m", "1h", "1h 5m", "23h 59m", "1d", "2d 3h", "100d"]))
    func duration(seconds: Double, expected: String) {
        #expect(Reading.duration(seconds: seconds) == expected)
    }

    @Test(
        "The time of day, rounded to the minute, and the day unless it is today; far away, the date is enough",
        arguments: zip(
            [0, 7799, 14_400, 57_599, 57_600, 262_800, -28_801, 604_799, 662_400, 1_440_000],
            [
                "8:00 AM", "10:10 AM", "12:00 PM", "Sat 12:00 AM", "Sat 12:00 AM", "Mon 9:00 AM", "12:00 AM",
                "Fri 8:00 AM", "Jan 23", "Feb 1",
            ]))
    func clock(secondsFromNow: Double, expected: String) {
        let now = Scenario.now.timeIntervalSince1970
        #expect(Reading.clock(now + secondsFromNow, now: now, calendar: Scenario.calendar) == expected)
    }

    @Test(
        "With a clock of 24 hours, there is no AM and no PM",
        arguments: zip([0, -28_800, 19_800, 57_599, 62_700], ["8:00", "0:00", "13:30", "Sat 0:00", "Sat 1:25"]))
    func twentyFourHours(secondsFromNow: Double, expected: String) {
        let now = Scenario.now.timeIntervalSince1970
        let clock = Reading.clock(
            now + secondsFromNow, now: now, calendar: Scenario.calendar, hasTwentyFourHours: true)
        #expect(clock == expected)
        let evening = Reading.beginning(now - 40_000, now: now, calendar: Scenario.calendar, hasTwentyFourHours: true)
        #expect(evening == "20:53")
    }

    @Test(
        "The time it began within half a day, the day before that, or the date when that is more than a week ago",
        arguments: zip(
            [0, 10_201, 28_799, 28_831, 43_199, 43_201, 115_200, 115_231, 604_000, 633_600, 633_631],
            [
                "8:00 AM", "5:10 AM", "12:00 AM", "11:59 PM", "8:00 PM", "yesterday", "yesterday", "last Wed",
                "last Fri",
                "last Fri", "Jan 7",
            ]))
    func beginning(secondsAgo: Double, expected: String) {
        let now = Scenario.now.timeIntervalSince1970
        #expect(Reading.beginning(now - secondsAgo, now: now, calendar: Scenario.calendar) == expected)
    }

    @Test(
        "Whole numbers with commas",
        arguments: zip(
            [0, 999, 1000, 118_419, 1_234_567, 1_000_000], ["0", "999", "1,000", "118,419", "1,234,567", "1,000,000"]))
    func count(value: Int, expected: String) {
        #expect(Reading.count(value) == expected)
    }

    @Test(
        "Tokens in thousands, millions or billions, rounded",
        arguments: zip(
            [
                0, 499, 500, 29_885, 999_499, 999_500, 1_000_000, 1_049_999, 1_050_000, 2_000_000, 999_940_000,
                999_960_000,
                1_000_000_000, 2_340_000_000, .max,
            ],
            [
                "0", "0", "1K", "30K", "999K", "1M", "1M", "1M", "1.1M", "2M", "999.9M", "1B", "1B", "2.3B", "999.9B",
            ]))
    func tokens(value: Int, expected: String) {
        #expect(Reading.tokens(value) == expected)
    }

    @Test(
        "What is short is timed to the second",
        arguments: zip(
            [-3, 0, 59.9, 60, 72, 599, 600, 4000, 1e300],
            ["0s", "0s", "59s", "1m", "1m 12s", "9m 59s", "10m", "1h 6m", "100d"]))
    func elapsed(seconds: Double, expected: String) {
        #expect(Reading.elapsed(seconds) == expected)
    }

    @Test(
        "Slow steps have a length, and fast ones a number",
        arguments: zip(
            [540, 60, 59, 23, 1, 0.5, 0],
            ["9m each", "1m each", "61 an hour", "157 an hour", "3,600 an hour", "120 a minute", "60,000 a minute"]))
    func pace(seconds: Double, expected: String) {
        #expect(Reading.pace(seconds) == expected)
    }

    @Test(
        arguments: zip(
            [1, 2, 3, 4, 11, 12, 13, 21, 22, 103, 111, 1002],
            ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "103rd", "111th", "1,002nd"]))
    func ordinal(value: Int, expected: String) {
        #expect(Reading.ordinal(value) == expected)
    }

    @Test(
        arguments: zip(
            [0, 0.004, 0.005, 4.27, 99.996, 1004.5, 48_200, 1e300],
            ["$0.00", "$0.00", "$0.01", "$4.27", "$100.00", "$1,004.50", "$48,200.00", "$999,999.00"]))
    func dollars(value: Double, expected: String) {
        #expect(Reading.dollars(value) == expected)
    }

    @Test(
        "There are words for every number, also for one that only a damaged file can hold",
        arguments: [
            (-.infinity, 0, "<1m", "0s", "$0.00"), (-1e18, 0, "<1m", "0s", "$0.00"), (.nan, 0, "<1m", "0s", "$0.00"),
            (1e18, 999, "100d", "100d", "$999,999.00"), (.infinity, 999, "100d", "100d", "$999,999.00"),
        ] as [(Double, Int, String, String, String)])
    func impossibleNumbers(value: Double, percentage: Int, duration: String, elapsed: String, dollars: String) {
        #expect(Reading.percentage(value) == percentage)
        #expect(Reading.duration(seconds: value) == duration)
        #expect(Reading.elapsed(value) == elapsed)
        #expect(Reading.dollars(value) == dollars)
        #expect(CacheUse(hitRatio: value, written: 9, isLongLived: true).read != .max)
    }
}
