/// How full the context can get before Claude Code compacts it: the model's whole window, or less when a smaller size
/// is set. Claude Code says what percentage of this window is used, but not how large it is.
enum AutoCompactWindow {
    /// The size that explains the percentage, which is a whole number: the model's window, or else the roundest one
    /// that does. Nil when that is open, above all before the first answer.
    static func size(used: Int, percentage: Double, modelWindow: Int) -> Int? {
        guard (1...100).contains(percentage) else { return nil }
        let share = Double(used) * 100
        let sizes = share / (percentage + 0.5)...share / (percentage - 0.5)
        if sizes.contains(Double(modelWindow)) { return modelWindow }
        // In a range as wide as this, more than one round number can fit.
        guard sizes.upperBound < Double(modelWindow), sizes.upperBound - sizes.lowerBound < 100_000 else { return nil }
        // A percentage that stops at 100 can belong to a smaller size, too: then only one that somebody would choose
        // counts.
        let steps = percentage < 100 ? [100_000.0, 50_000, 10_000, 1_000] : [100_000, 50_000]
        return steps.lazy
            .map { step in (share / percentage / step).rounded() * step }
            .first(where: sizes.contains)
            .map { Int($0) }
    }
}

/// Whether Claude Code compacts a session by itself, and when.
struct AutoCompact: Equatable {
    /// It begins before the window is full, because the summary and one more answer need room, too: at about 367K of
    /// 400K, and at about 967K of 1M.
    /// https://code.claude.com/docs/en/model-config#compaction-near-400k-on-a-1m-model
    private static let reserve = 33_000
    /// The smallest window that somebody can choose. How much room is kept in a smaller one, as some models have it,
    /// nobody says.
    private static let smallestWindow = 100_000

    var isOn = true
    /// At how many percent of the window it is to begin, when somebody wants that earlier.
    var share: Double?

    /// How full a window can get until then. Nil when nobody can tell.
    func start(in window: Int) -> Int? {
        guard window >= Self.smallestWindow else { return nil }
        let latest = window - Self.reserve
        return share.map { min(latest, Int(Double(window) * $0 / 100)) } ?? latest
    }
}

extension AutoCompact {
    /// `settings` are those in force, the one that counts most at the end: https://code.claude.com/docs/en/env-vars and
    /// https://code.claude.com/docs/en/settings-reference#autocompactenabled
    init(environment: [String: String], settings: [JSONObject]) {
        let isSet = { (name: String) in !["", "0", "false"].contains((environment[name] ?? "").lowercased()) }
        isOn =
            !isSet("DISABLE_AUTO_COMPACT") && !isSet("DISABLE_COMPACT")
            && settings.compactMap { $0.bool("autoCompactEnabled") }.last != false
        share = environment["CLAUDE_AUTOCOMPACT_PCT_OVERRIDE"].flatMap(Double.init).flatMap {
            (1...100).contains($0) ? $0 : nil
        }
    }
}
