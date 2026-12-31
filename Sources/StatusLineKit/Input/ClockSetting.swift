import Foundation

/// Whether the user's Mac shows the time with 24 hours, or with AM and PM.
struct ClockSetting {
    private struct Entry: Codable {
        var hasTwentyFourHours: Bool
        var askedAt: Date
    }

    /// It takes macOS some milliseconds to say, and hardly anybody ever changes it.
    static let pause: TimeInterval = 3600

    var cache: Cache
    var ask: () -> Bool = { [.zeroToTwentyThree, .oneToTwentyFour].contains(Locale.current.hourCycle) }

    func hasTwentyFourHours(now: Date) -> Bool {
        if let entry: Entry = cache.value(for: "clock"), !now.isOver(Self.pause, since: entry.askedAt) {
            return entry.hasTwentyFourHours
        }
        let entry = Entry(hasTwentyFourHours: ask(), askedAt: now)
        cache.store(entry, for: "clock")
        return entry.hasTwentyFourHours
    }
}
