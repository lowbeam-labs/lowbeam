import Foundation

/// Claude has stopped, and Claude Code goes on by itself at a certain time. All times are in seconds since 1970.
struct Pause: Codable, Equatable {
    enum Reason: String, Codable {
        /// A usage limit has to reset first:
        /// https://code.claude.com/docs/en/interactive-mode#wait-for-a-usage-limit-to-reset
        case limit
        /// An error came in the way of a goal, and Claude Code tries again.
        case retry
    }

    var reason: Reason
    var began: Double
    /// When it goes on, or nil when nobody could read that. It is worked out at once: later, the Mac can be in another
    /// time zone.
    var end: Double?
    /// Whether the user has sent something since then. When that is refused as well, the pause goes on.
    var isInterrupted = false

    /// `end` is in the words of Claude Code: "7:30pm", "Dec 24 at 8am" or "Jan 2, 2027 at 8am" for a limit, and "1 min"
    /// for another try.
    init(for reason: Reason, began: Double, until end: String, calendar: Calendar) {
        (self.reason, self.began) = (reason, began)
        self.end =
            switch reason {
            case .limit: Self.moment(end, after: began, calendar)
            case .retry: end.wholeMatch(of: /(\d{1,3}) min/).flatMap { Double($0.1) }.map { began + 60 * $0 }
            }
    }

    private static func moment(_ words: String, after start: Double, _ calendar: Calendar) -> Double? {
        let pattern = /(?:([A-Z][a-z]{2}) (\d{1,2})(?:, (\d{4}))? at )?(\d{1,2})(?::(\d\d))?(am|pm)/
        guard let match = words.wholeMatch(of: pattern), let hour = Int(match.4), 1...12 ~= hour else { return nil }
        var moment = DateComponents(hour: hour % 12 + (match.6 == "pm" ? 12 : 0))
        moment.minute = match.5.flatMap { Int($0) } ?? 0
        if let name = match.1 {
            guard let month = MonthNames.short.firstIndex(of: String(name)) else { return nil }
            (moment.year, moment.month, moment.day) = (
                match.3.flatMap { Int($0) }, month + 1, match.2.flatMap { Int($0) }
            )
        }
        // The seconds are left out, so it can seem to be over before it has begun.
        return calendar.nextDate(
            after: Date(timeIntervalSince1970: start - 60), matching: moment, matchingPolicy: .nextTime)?
            .timeIntervalSince1970
    }
}
