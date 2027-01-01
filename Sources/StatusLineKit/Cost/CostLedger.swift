import Foundation

/// What Claude Code has cost on this Mac, by day and by month. It only says what a session has cost so far, so whatever
/// that has grown by since the last look is added to the day of this look.
struct CostLedger: Codable, Equatable {
    /// A calendar day as a number such as 20261221, whose first six digits are its month.
    struct Day: RawRepresentable, Codable, Equatable {
        var rawValue: Int

        /// With its year.
        var month: Int { rawValue / 100 }

        /// Such as Dec 21.
        var name: String { Reading.date(month: rawValue / 100 % 100, day: rawValue % 100) }
    }

    /// Nobody can say what was spent before the ledger began. So there is no total for its first day, and that of its
    /// first month says since when it counts.
    struct Totals: Equatable {
        enum Beginning: Equatable {
            case month
            case day(Day)
            /// Seconds since 1970.
            case moment(Double)
        }

        struct Month: Equatable {
            var cost: Double
            var begins = Beginning.month
            /// When it began to count, in seconds since 1970. Nil when it counts all of the month.
            var since: Double?
        }

        var today: Double?
        var month: Double?
        var monthBegins = Beginning.month
        /// What the account that was asked for has used this month. Nil before its first cost.
        var account: Month?
    }

    /// One look at a session: what it has cost so far, and since when.
    struct Look {
        var session: String
        var cost: Double
        /// Seconds since 1970.
        var time: Double
        /// How long the session has been running, in seconds.
        var duration: Double
        /// What the cost covers.
        var period = CountPeriod.session
        /// Who pays for it, when that is no plan whose limits say how much of it is used.
        var account: String?
    }

    /// The cost of a session as one process counts it. The next process to resume the session goes on from there, or
    /// starts again from zero when the last one was killed.
    private struct Count: Codable, Equatable {
        var session: String
        /// When it would have started without a break, in seconds since 1970. This tells two counts of a session apart.
        var start: Double
        var cost: Double
        var lastSeen: Day
    }

    /// What had been spent when the ledger went on to another day.
    private struct Left: Codable, Equatable {
        var day: Day
        var today: Double
        var month: Double
    }

    /// How far off a start may be, in seconds.
    private static let tolerance = 60.0
    /// How often it can have gone on to another day since it has left the one that it goes back to.
    private static let limit = 20

    private let firstDay: Day
    /// When it began, in seconds since 1970. Nil when nobody knows more than the day.
    private var firstMoment: Double?
    private var day: Day
    private var today = 0.0
    private var month = 0.0
    private var counts: [Count] = []
    /// It can go back to one of these: the clock was wrong for a moment, or two sessions go by different time zones.
    /// The newest is the last one. Nil before the first time.
    private var left: [Left]?
    /// What each of the accounts has cost, without its sessions. Nil before the first one.
    private var accounts: [String: CostLedger]?

    init(firstDay: Day, at firstMoment: Double? = nil) {
        self.firstDay = firstDay
        self.firstMoment = firstMoment
        day = firstDay
    }

    mutating func record(_ look: Look, on day: Day) {
        turn(to: day)
        let start = look.time - look.duration
        let starts = counts.map { $0.session == look.session ? $0.start : -.infinity }
        let known = starts.nearest(to: start, within: Self.tolerance)
        let index = known ?? counts.endIndex
        if known == nil {
            counts.append(Count(session: look.session, start: start, cost: costBefore(look), lastSeen: self.day))
        }
        counts[index].lastSeen = self.day
        // Two looks can arrive in the wrong order: only a new high is new spending.
        if look.cost > counts[index].cost {
            if let account = look.account, accounts?[account] == nil {
                accounts = (accounts ?? [:]).merging([account: CostLedger(firstDay: day, at: look.time)]) { $1 }
            }
            add(look.cost - counts[index].cost, on: day, for: look.account)
            counts[index].cost = look.cost
        }
    }

    /// Adds a cost that no session shows. An account begins with a session, and not with this.
    mutating func add(_ cost: Double, on day: Day, for account: String? = nil) {
        turn(to: day)
        today += cost
        month += cost
        if let account { accounts?[account]?.add(cost, on: day) }
    }

    func totals(on day: Day, of account: String? = nil) -> Totals {
        var ledger = self
        ledger.turn(to: day)
        let used = account.flatMap { accounts?[$0]?.month(on: day) }
        if day.rawValue <= firstDay.rawValue {
            return firstMoment.map { Totals(month: ledger.month, monthBegins: .moment($0), account: used) }
                ?? Totals(account: used)
        }
        return Totals(
            today: ledger.today, month: ledger.month,
            monthBegins: firstDay.month < day.month ? .month : .day(firstDay), account: used)
    }

    private func month(on day: Day) -> Totals.Month? {
        let totals = totals(on: day)
        return totals.month.map {
            .init(cost: $0, begins: totals.monthBegins, since: totals.monthBegins == .month ? nil : firstMoment)
        }
    }

    /// How much of the cost was there before the first look at a count. Claude Code shows a session before it spends
    /// anything, so whatever an unknown one has cost by then is older, and nobody recorded on which days it grew. The
    /// same goes for one that has gone back to something older. Only one that has just begun was not seen in time.
    private func costBefore(_ look: Look) -> Double {
        switch look.period {
        case .since(let start) where look.time - start < Self.tolerance: return 0
        case .incomplete: return look.cost
        default:
            let recorded = counts.filter { $0.session == look.session }.map(\.cost).max()
            return min(recorded ?? look.cost, look.cost)
        }
    }

    /// Goes on to another day, and forgets the sessions that were seen on neither of the two: when one comes back, it
    /// is seen before it spends anything. Of the others, all counts stay, because a session can go back to an earlier
    /// one.
    private mutating func turn(to day: Day) {
        guard day != self.day else { return }
        let seen = Set(counts.filter { [self.day, day].contains($0.lastSeen) }.map(\.session))
        counts.removeAll { !seen.contains($0.session) }
        let known = ((left ?? []) + [Left(day: self.day, today: today, month: month)]).suffix(Self.limit)
        today = known.last { $0.day == day }?.today ?? 0
        month = known.last { $0.day.month == day.month }?.month ?? 0
        left = Array(known)
        self.day = day
    }
}

extension CostLedger.Day {
    init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        rawValue = ((parts.year ?? 0) * 100 + (parts.month ?? 0)) * 100 + (parts.day ?? 0)
    }
}
