import Foundation

/// Has /usage asked for the limits of whoever does not hear of them with an answer, as on Team and Enterprise. Claude
/// Code reads for that what it has written down in the last week, which can take a minute where that is much. So it is
/// asked rarely, and the more rarely the longer it takes.
struct UsageDesk {
    private struct Entry: Codable {
        var askedAt: Date
        /// For how long nobody asks again after that.
        var rest = pace
        /// How many times in a row it has answered without a report.
        var misses = 0
        /// What it has said last, by the names of the limits, and nothing where there are none. Nil before the first
        /// answer.
        var limits: [String: StatusInput.Limit]?
        /// When it has last said so.
        var toldAt: Date?
    }

    static let timeout: TimeInterval = 600
    private static let pace: TimeInterval = 600
    /// It rests for so many times as long as it has taken.
    private static let patience = 30.0
    /// That long at most after an answer, and where there are no such limits: somebody can sign in with another account.
    private static let calmPace: TimeInterval = 3600

    /// Has to last for as long as the longest limit.
    var cache: Cache
    var book: LimitBook
    var signIn: SignIn
    /// When Claude Code was started in this window. Nil when nobody knows.
    var openedAt: Date?
    /// Has it asked in the background.
    var ask: () -> Void

    private var key: String { (["usage", book.account ?? ""] + signIn.names).joined(separator: "\n") }

    /// What is known for a session that has had its last answer and its last login at these times, in seconds since 1970.
    /// What was used since it was asked for is only known after the next time, and without an answer nothing was.
    func readings(answeredAt: Double, loggedInAt: Double? = nil, now: Date) -> LimitReadings {
        var entry: Entry? = cache.value(for: key)
        // What it has said before a login can be about another account. A login that is still to come is none: the clock
        // was set back.
        if let loggedInAt, loggedInAt <= now.timeIntervalSince1970,
            let askedAt = entry?.askedAt.timeIntervalSince1970, askedAt < loggedInAt
        {
            entry = nil
        }
        let isDue = { (entry: Entry) in
            let askedAt = entry.askedAt.timeIntervalSince1970
            // A window that was opened since then can have another account, so it does not wait for that long.
            let isNewer = openedAt.map { $0 > entry.askedAt && $0 <= now } ?? false
            let rest = isNewer ? min(entry.rest, entry.rest > Self.pace ? Self.pace : 0) : entry.rest
            // When that is still to come, the clock was set back.
            return now.isOver(rest, since: entry.askedAt)
                && (askedAt < answeredAt || askedAt > now.timeIntervalSince1970)
        }
        var isUnderway = entry.map { !now.isOver(Self.pace, since: $0.askedAt) } ?? false
        if entry.map(isDue) ?? true {
            var asked = entry ?? Entry(askedAt: now)
            asked.askedAt = now
            isUnderway = cache.store(asked, for: key, before: ask)
        }
        guard let limits = entry?.limits else { return LimitReadings(awaited: isUnderway ? .usage : nil) }
        return LimitReadings(
            known: book.readings(of: Self.byKind(limits), at: now),
            lookedUpAt: limits.isEmpty ? nil : entry?.toldAt?.timeIntervalSince1970)
    }

    /// Takes what it has answered, and how many seconds that has taken.
    func update(_ result: CommandResult, took: TimeInterval, now: Date) {
        var entry: Entry = cache.value(for: key) ?? Entry(askedAt: now)
        let former = Self.byKind(entry.limits ?? [:])
        var limits = former
        entry.rest = max(Self.pace, min(took, Self.timeout) * Self.patience)
        // When it has not answered at all, nothing is known that was not known before.
        if case .finished(succeeded: true, let output) = result {
            entry.rest = min(entry.rest, Self.calmPace)
            let report = UsageReport(printed: Data(output))
            entry.misses = report == nil ? entry.misses + 1 : 0
            if let told = report?.limits {
                (limits, entry.toldAt) = (told, now)
                book.hear(told, after: former, at: now)
            } else if entry.misses > 1 {
                // Without a report, the account has no such limits. But once can be a mishap, like a login that is just
                // being renewed.
                (limits, entry.rest) = ([:], Self.calmPace)
            }
        }
        entry.limits = Dictionary(uniqueKeysWithValues: limits.map { ($0.key.rawValue, $0.value) })
        cache.store(entry, for: key)
    }

    private static func byKind(_ limits: [String: StatusInput.Limit]) -> [LimitKind: StatusInput.Limit] {
        limits.reduce(into: [:]) { all, limit in LimitKind(rawValue: limit.key).map { all[$0] = limit.value } }
    }
}
