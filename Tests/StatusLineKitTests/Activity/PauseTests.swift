import Foundation
import Testing

@testable import StatusLineKit

struct PauseTests {
    /// How many seconds after the start of the wait a limit resets, which is 22:13:20 in Greenwich on November 14,
    /// 2023.
    private func reset(_ end: String, after seconds: Double = 0, in zone: String = "GMT") throws -> Double? {
        var calendar = Scenario.calendar
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let began = Talk.start + seconds
        return Pause(for: .limit, began: began, until: end, calendar: calendar).end.map { $0 - began }
    }

    @Test(
        "It resets at the next time of day that Claude Code names, or on the day it names",
        arguments: zip(
            [
                "11pm", "10:14pm", "10:13pm", "10:12pm", "12am", "12:05am", "1am", "12pm", "Nov 16 at 1:52am",
                "Dec 24 at 10:13pm", "Jan 2 at 8am", "Jan 2, 2025 at 8am",
            ],
            [
                // The seconds are left out, so it can seem to be over.
                2800, 40, -20, 86_320, 6400, 6700, 10_000, 49_600, 99_520,
                40 * 86_400 - 20, 48 * 86_400 + 35_200, (48 + 366) * 86_400 + 35_200,
            ] as [Double]))
    func readable(end: String, expected: Double) throws {
        #expect(try reset(end) == expected)
    }

    @Test(
        "What nobody can read has no time",
        arguments: [
            "", "13pm", "0am", "7:3pm", "7:60pm", "19:30", "tomorrow at 8am", "Foo 3 at 8am", "Dec at 8am", "7:30 pm",
            "Dec 24, 24 at 8am",
        ])
    func unreadable(end: String) throws {
        #expect(try reset(end) == nil)
    }

    @Test("Another try comes in so many minutes")
    func retry() {
        let end = { (words: String) in
            Pause(for: .retry, began: 1000, until: words, calendar: Scenario.calendar).end
        }
        #expect(end("1 min") == 1060 && end("5 min") == 1300 && end("60 min") == 4600)
        #expect(end("") == nil && end("7:30pm") == nil && end("a min") == nil && end("1000 min") == nil)
    }

    @Test("The time is that of the Mac, also when its clock is changed in between")
    func timeZones() throws {
        #expect(try reset("3:30pm", in: "America/Los_Angeles") == 4600)
        #expect(try reset("4am", in: "Asia/Kolkata") == 1000)
        // On November 5, there are two times 1:30, and the first one comes first. On March 10, there is no 2:30.
        let day = 86_400.0
        #expect(try reset("1:30am", after: -10 * day, in: "America/Los_Angeles") == 37_000)
        #expect(try reset("2:30am", after: 117 * day - 20 * 3600, in: "America/Los_Angeles") == 28_000)
    }
}
