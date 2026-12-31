import Foundation

/// Numbers and times as the status line writes them.
enum Reading {
    /// Rounded down, so that 100 means all of it, and a color changes exactly when the number beside it does.
    static func percentage(_ value: Double) -> Int {
        min(max(Int(clamping: value), 0), 999)
    }

    static func duration(seconds: Double) -> String {
        let minutes = min(max(Int(clamping: seconds), 0), 100 * 86_400) / 60
        return switch minutes {
        case 0: "<1m"
        case ..<60: "\(minutes)m"
        case ..<1440: twoUnits(minutes / 60, "h", minutes % 60, "m")
        default: twoUnits(minutes / 1440, "d", minutes / 60 % 24, "h")
        }
    }

    /// How long something has been going on, to the second as long as that is short.
    static func elapsed(_ seconds: Double) -> String {
        let whole = min(max(Int(clamping: seconds), 0), 100 * 86_400)
        return switch whole {
        case ..<60: "\(whole)s"
        case ..<600: twoUnits(whole / 60, "m", whole % 60, "s")
        default: duration(seconds: seconds)
        }
    }

    /// Such as 2h 10m, or 2h when nothing is left.
    private static func twoUnits(_ large: Int, _ largeUnit: String, _ small: Int, _ smallUnit: String) -> String {
        "\(large)\(largeUnit)" + (small == 0 ? "" : " \(small)\(smallUnit)")
    }

    /// The time of day, with the day of the week when that is not today, or only the date when it is more than a week
    /// away.
    static func clock(_ time: Double, now: Double, calendar: Calendar, hasTwentyFourHours: Bool = false) -> String {
        let moment = Moment(time, now: now, calendar: calendar, hasTwentyFourHours: hasTwentyFourHours)
        return switch moment.daysAway {
        case 0: moment.timeOfDay
        case -7...7: "\(moment.weekday) \(moment.timeOfDay)"
        default: moment.date
        }
    }

    /// When something that is still going on began.
    static func beginning(
        _ time: Double, now: Double, calendar: Calendar, hasTwentyFourHours: Bool = false
    ) -> String {
        let moment = Moment(time, now: now, calendar: calendar, hasTwentyFourHours: hasTwentyFourHours)
        return switch moment.daysAway {
        case 0: moment.timeOfDay
        // In the night, the evening before is not a day ago.
        case -1 where now - time < 12 * 3600: moment.timeOfDay
        case -1: "yesterday"
        case -7 ..< -1: "last \(moment.weekday)"
        default: moment.date
        }
    }

    private struct Moment {
        /// Below zero for the days before today.
        var daysAway: Int
        var timeOfDay: String
        var weekday: String
        var date: String

        /// What is over is shown as a clock on the wall has shown it, and what is still to come is rounded to the
        /// minute. A limit can begin and end a second before the full hour, which is meant.
        init(_ time: Double, now: Double, calendar: Calendar, hasTwentyFourHours: Bool) {
            let instant = Date(timeIntervalSince1970: time + (time > now ? 30 : 1))
            let parts = calendar.dateComponents([.weekday, .hour, .minute], from: instant)
            let (hour, minute) = (parts.hour ?? 0, parts.minute ?? 0)
            let minutes = padded(minute, to: 2)
            timeOfDay =
                hasTwentyFourHours
                ? "\(hour):\(minutes)" : "\((hour + 11) % 12 + 1):\(minutes) \(hour < 12 ? "AM" : "PM")"
            weekday = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][(parts.weekday ?? 1) - 1]
            date = Reading.date(instant, calendar: calendar)
            let days = [Date(timeIntervalSince1970: now), instant].map(calendar.startOfDay)
            daysAway = calendar.dateComponents([.day], from: days[0], to: days[1]).day ?? 0
        }
    }

    /// A day of the year, such as Dec 9.
    static func date(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return self.date(month: parts.month ?? 1, day: parts.day ?? 1)
    }

    static func date(month: Int, day: Int) -> String {
        "\(MonthNames.short[(month - 1) % 12]) \(day)"
    }

    /// In thousands, millions or billions, the way context windows are given.
    static func tokens(_ value: Int) -> String {
        let value = Double(min(value, 999_900_000_000))
        let thousands = Int(clamping: (value / 1000).rounded())
        guard thousands >= 1000 else { return thousands == 0 ? "0" : "\(thousands)K" }
        let millions = tenths(of: value / 1_000_000)
        return millions >= 10_000 ? "\(decimal(tenths(of: value / 1_000_000_000)))B" : "\(decimal(millions))M"
    }

    private static func tenths(of value: Double) -> Int { Int(clamping: (value * 10).rounded()) }

    private static func decimal(_ tenths: Int) -> String {
        tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    /// How fast something goes that takes so many seconds for each one.
    static func pace(_ seconds: Double) -> String {
        switch seconds {
        case 60...: "\(duration(seconds: seconds)) each"
        case 1...: "\(count(Int((3600 / seconds).rounded()))) an hour"
        default: "\(count(Int((60 / max(seconds, 0.001)).rounded()))) a minute"
        }
    }

    static func dollars(_ value: Double) -> String {
        let cents = Int(clamping: (min(max(value, 0), 999_999) * 100).rounded())
        return "$\(count(cents / 100)).\(padded(cents % 100, to: 2))"
    }

    /// Without cents when there are none.
    static func roundDollars(_ value: Double) -> String {
        let text = dollars(value)
        return text.hasSuffix(".00") ? String(text.dropLast(3)) : text
    }

    /// With commas between the thousands.
    static func count(_ value: Int) -> String {
        value < 1000 ? "\(value)" : "\(count(value / 1000)),\(padded(value % 1000, to: 3))"
    }

    /// Such as 2nd, 13th or 21st.
    static func ordinal(_ value: Int) -> String {
        let ending =
            switch (value % 100, value % 10) {
            case (11...13, _): "th"
            case (_, 1): "st"
            case (_, 2): "nd"
            case (_, 3): "rd"
            default: "th"
            }
        return count(value) + ending
    }

    private static func padded(_ value: Int, to digits: Int) -> String {
        let text = "\(value)"
        return String(repeating: "0", count: max(0, digits - text.count)) + text
    }
}
