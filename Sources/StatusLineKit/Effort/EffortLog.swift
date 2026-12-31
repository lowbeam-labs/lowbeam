/// The effort level that every session was set to last. Claude Code forgets it when a session ends.
struct EffortLog {
    private struct Entry: Codable, Equatable {
        var level: String
        /// When the session was last in use, so that the entry outlives the others.
        var day: Int
    }

    var cache: Cache

    func record(_ level: String, of session: String, on day: CostLedger.Day) {
        let entry = Entry(level: level, day: day.rawValue)
        guard entry != self.entry(of: session) else { return }
        cache.store(entry, for: key(of: session))
    }

    func level(of session: String) -> String? {
        entry(of: session)?.level
    }

    private func entry(of session: String) -> Entry? {
        cache.value(for: key(of: session))
    }

    private func key(of session: String) -> String { "effort\n\(session)" }
}
