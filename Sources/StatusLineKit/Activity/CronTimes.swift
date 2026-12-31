import Foundation

/// The times that a cron expression with five fields names:
/// https://code.claude.com/docs/en/scheduled-tasks#cron-expression-reference
struct CronTimes {
    /// Nobody looks further ahead than this many days.
    private static let reach = 31

    private let minutes: Set<Int>
    private let hours: Set<Int>
    private let days: Set<Int>
    private let months: Set<Int>
    /// Sunday is 0 as well as 7.
    private let weekdays: Set<Int>
    /// Whether a day of the month or a day of the week is enough. That is so when both are restricted.
    private let isEither: Bool
    private let calendar: Calendar

    /// Nil when nobody can read it.
    init?(_ expression: String, calendar: Calendar) {
        let fields = expression.split(separator: " ")
        guard fields.count == 5, let minutes = Self.numbers(fields[0], in: 0...59),
            let hours = Self.numbers(fields[1], in: 0...23), let days = Self.numbers(fields[2], in: 1...31),
            let months = Self.numbers(fields[3], in: 1...12), let weekdays = Self.numbers(fields[4], in: 0...7)
        else { return nil }
        (self.minutes, self.hours, self.days, self.months, self.weekdays) = (minutes, hours, days, months, weekdays)
        isEither = !fields[2].hasPrefix("*") && !fields[4].hasPrefix("*")
        self.calendar = calendar
    }

    /// The first one after this time, both in seconds since 1970. It goes from minute to minute, but not through hours
    /// and days that are out of the question. So it is right on the days when the clock is changed, too.
    func next(after start: Double) -> Double? {
        var time = (start / 60).rounded(.down) * 60 + 60
        while time - start < Double(Self.reach) * 86_400 {
            let date = Date(timeIntervalSince1970: time)
            let parts = calendar.dateComponents([.month, .day, .weekday, .hour, .minute], from: date)
            guard let month = parts.month, let day = parts.day, let weekday = parts.weekday, let hour = parts.hour,
                let minute = parts.minute
            else { return nil }
            if !months.contains(month) || !contains(day: day, weekday: weekday - 1) {
                guard let end = calendar.dateInterval(of: .day, for: date)?.end else { return nil }
                time = end.timeIntervalSince1970
            } else if !hours.contains(hour) {
                time += Double(60 - minute) * 60
            } else if !minutes.contains(minute) {
                time += 60
            } else {
                return time
            }
        }
        return nil
    }

    /// Whether all of them are equally far apart, but for the days when the clock is changed.
    var areEvenlySpaced: Bool {
        guard days.count == 31, months.count == 12 else { return false }
        let weekdays = Set(weekdays.map { $0 % 7 })
        if weekdays.count < 7 { return weekdays.count == 1 && hours.count == 1 && minutes.count == 1 }
        return hours.count == 24
            ? Self.areEvenlySpaced(minutes, in: 60) : minutes.count == 1 && Self.areEvenlySpaced(hours, in: 24)
    }

    /// The same for numbers on a dial.
    private static func areEvenlySpaced(_ numbers: Set<Int>, in dial: Int) -> Bool {
        let step = dial / numbers.count
        return dial % numbers.count == 0 && Set(numbers.map { $0 % step }).count == 1
    }

    private func contains(day: Int, weekday: Int) -> Bool {
        let isWeekday = weekdays.contains(weekday) || weekday == 0 && weekdays.contains(7)
        return isEither ? days.contains(day) || isWeekday : days.contains(day) && isWeekday
    }

    /// The numbers that a field names: a list of numbers, of ranges such as 1-5, and of stars, which stand for all.
    /// Behind a range or a star can be a step, such as */15.
    private static func numbers(_ field: Substring, in range: ClosedRange<Int>) -> Set<Int>? {
        var numbers: Set<Int> = []
        for part in field.split(separator: ",", omittingEmptySubsequences: false) {
            let pieces = part.split(separator: "/", omittingEmptySubsequences: false)
            let ends =
                pieces[0] == "*"
                ? [range.lowerBound, range.upperBound]
                : pieces[0].split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
            guard pieces.count <= 2, ends.count == (pieces[0].contains { "-*".contains($0) } ? 2 : 1),
                let first = ends.first,
                let last = ends.last, first <= last, range.contains(first), range.contains(last)
            else { return nil }
            guard pieces.count == 2 else {
                numbers.formUnion(first...last)
                continue
            }
            guard ends.count == 2, let step = Int(pieces[1]), step > 0 else { return nil }
            numbers.formUnion(stride(from: first, through: last, by: step))
        }
        return numbers
    }
}
