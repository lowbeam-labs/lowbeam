import Foundation

/// The limits that Claude Code tells a status line of, or in /usage, in the order they are shown. Which of them apply
/// depends on the account.
enum LimitKind: String, CaseIterable {
    case fiveHour = "five_hour"
    case sevenDay = "seven_day"
    /// What a company lets somebody spend, behind a Claude apps gateway or beyond the limits of a plan.
    case spend = "spend_limit"

    /// Whether it comes with a plan, and not from a company.
    var isOfPlan: Bool { self != .spend }

    static let icon = "⏳"

    var label: String {
        switch self {
        case .fiveHour: "5-hour limit"
        case .sevenDay: "Weekly limit"
        case .spend: "Spend limit"
        }
    }

    /// The months of a spend limit begin and end at midnight in Greenwich.
    private static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// When the window that resets at this time has begun. Nil for a spend limit that does not say how long it is.
    func start(of limit: StatusInput.Limit) -> Double? {
        guard let end = limit.resetsAt else { return nil }
        let hour = 3600.0
        switch (self, limit.period) {
        case (.fiveHour, _): return end - 5 * hour
        case (.sevenDay, _), (.spend, .weekly): return end - 7 * 24 * hour
        case (.spend, .daily): return end - 24 * hour
        case (.spend, .monthly):
            return Self.calendar.date(byAdding: .month, value: -1, to: Date(timeIntervalSince1970: end))?
                .timeIntervalSince1970
        case (.spend, nil): return nil
        }
    }
}
