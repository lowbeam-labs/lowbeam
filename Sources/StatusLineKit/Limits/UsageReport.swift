import Foundation

/// What Claude Code answers to /usage. It also knows the limits of accounts that do not hear of them with an answer, as on
/// Team and Enterprise: https://code.claude.com/docs/en/agent-sdk/typescript#sdkusagereport
struct UsageReport {
    /// Nil when Claude Code could not get them just now.
    private(set) var limits: [LimitKind: StatusInput.Limit]?

    /// The limits that all models share, as they are called there.
    private static let kinds = ["session": LimitKind.fiveHour, "weekly_all": .sevenDay]

    /// Asks for it without a window. No model has a part in that, so it costs nothing.
    static func command(settings: [String: Any]) -> Command {
        .claude(settings: settings, ["--output-format", "stream-json", "--verbose"])
    }
    static let question = "/usage"

    /// Nil when there is none in what was printed: whoever pays by use, or goes by a key or a cloud, has no such limits.
    init?(printed output: Data) {
        let reports = output.split(separator: UInt8(ascii: "\n")).lazy.compactMap { line in
            JSONObject(parsing: Data(line))?.object("usage_report")
        }
        guard let report = reports.first else { return nil }
        let answer = report.object("rate_limits")
        let spend = answer?.object("extra_usage").flatMap(StatusInput.Limit.init(credits:))
        guard let rows = answer?.list("limits") ?? spend.map({ _ in [] }) else { return }
        limits = rows.reduce(into: spend.map { [.spend: $0] } ?? [:]) { limits, row in
            // Nothing here comes near such a number, and a file with it would count as damaged.
            guard let kind = row.string("kind").flatMap({ Self.kinds[$0] }), let percentage = row.number("percent"),
                percentage < 1e6
            else { return }
            let end = row.string("resets_at").flatMap(Date.init(timestamp:))
            limits[kind] = .init(percentage: percentage, resetsAt: end?.timeIntervalSince1970)
        }
    }
}

extension StatusInput.Limit {
    /// What a company lets somebody spend in a month once the limits of the plan are used up. Nil before the first cent
    /// of that, and where no such limit is known. Their amounts are in cents.
    fileprivate init?(credits: JSONObject) {
        guard let whole = credits.count("monthly_limit").map(Double.init), whole > 0,
            let used = credits.count("used_credits").map(Double.init), used > 0,
            // They also count as turned off when all of them are used.
            credits.bool("is_enabled") == true || used >= whole
        else { return nil }
        let isInDollars = credits.string("currency")?.uppercased() == "USD"
        self.init(percentage: used / whole * 100, period: .monthly, dollars: isInDollars ? whole / 100 : nil)
    }
}
