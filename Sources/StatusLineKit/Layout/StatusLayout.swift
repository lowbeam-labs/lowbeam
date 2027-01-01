import Foundation

/// What the lines say, each of them about one thing: on the left what matters most, on the right what goes with it.
/// Pure: everything it reads is passed in, and it decides meaning and position, never color.
struct StatusLayout {
    static let warningPercentage = 70
    static let divider = " | "

    var input: StatusInput
    var git: GitStatus?
    var pullRequestDetails: PullRequestDetails?
    /// Nil when there is no session that anything could go on in.
    var activity: Activity?
    var spending = CostLedger.Totals()
    var prices: [ModelPrice] = []
    /// Seconds since 1970.
    var now: Double
    /// Whose clock and days of the week to use.
    var calendar: Calendar
    /// Whether that clock counts to 24, or to 12 with AM and PM.
    var hasTwentyFourHours = false
    var autoCompact = AutoCompact()
    var limits = LimitReadings()
    var repoNames: [String: String] = [:]
    /// What is worth building next here.
    var nextStep: NextStep?
    /// What from the world of AI would help most here.
    var upgrade: UpgradeStep?
    var home: String?
    var arrangement = Arrangement()
    /// The first thing in the choices of the user that nobody can make sense of.
    var mistake: String?

    /// `limit` is how many lines there can be. When the user has chosen the lines, those further down leave first.
    func lines(columns: Int, limit: Int = .max) -> [Line] {
        let names = arrangement.lines ?? LineName.allCases
        var rows = names.flatMap { name in
            layouts(of: name, columns: columns).map(arrangement.applied).filter { !$0.isEmpty }
                .map { (name: name, layout: $0) }
        }
        let mistakes = [mistake(columns: columns)].map(arrangement.applied).filter { !$0.isEmpty }
        for name in arrangement.lines?.reversed() ?? LineName.leaving where rows.count + mistakes.count > limit {
            guard rows.contains(where: { $0.name != name }) else { break }
            rows.removeAll { $0.name == name }
        }
        if names.contains(.pullRequest), !rows.contains(where: { $0.name == .pullRequest }),
            let place = rows.firstIndex(where: { $0.name == .project })
        {
            rows[place].layout = arrangement.applied(to: self.place(withPullRequest: true))
        }
        // Whoever has said how many there are at most gets no more, whatever is in them.
        let room = arrangement.height == nil ? rows.count : max(1, limit - mistakes.count)
        rows = Array(rows.prefix(room))
        // What has been used this month is with the cost when the line about limits has no place.
        if !rows.contains(where: { $0.name == .limits }), let place = rows.firstIndex(where: { $0.name == .cost }) {
            var layout = self
            layout.arrangement.lines = [.cost]
            rows[place].layout = arrangement.applied(to: layout.cost)
        }
        return (rows.map(\.layout) + mistakes).map { $0.line(columns: columns) }
    }

    private func layouts(of name: LineName, columns: Int) -> [LineLayout] {
        switch name {
        case .project: [place(withPullRequest: false)]
        case .pullRequest: [pullRequest]
        case .work: [work]
        case .arrival: [arrival]
        case .context: [context]
        case .limits: usageLimits
        case .cost: [cost]
        case .sessions: [everywhere]
        case .skills: [used]
        case .suggestion: [idea(columns: columns)]
        case .upgrade: [find(columns: columns)]
        }
    }

    /// A moment, as Reading.clock writes it.
    func clock(_ time: Double) -> String {
        Reading.clock(time, now: now, calendar: calendar, hasTwentyFourHours: hasTwentyFourHours)
    }

    /// Since when something is going on.
    func since(_ time: Double) -> String {
        "since "
            + Reading.beginning(time, now: now, calendar: calendar, hasTwentyFourHours: hasTwentyFourHours)
    }

    /// The one line for data that cannot be read.
    static func unreadable(
        directory: String, home: String?, columns: Int, arrangement: Arrangement = Arrangement()
    ) -> Line {
        let segments = [
            folder(name(ofDirectory: directory, home: home)),
            Segment(after: divider, [Run("no session data", .quiet)]),
        ]
        return arrangement.applied(to: LineLayout(left: segments)).line(columns: columns)
    }
}
