import Foundation

// MARK: - What does it cost

extension StatusLayout {
    var cost: LineLayout {
        guard let cost = input.cost else { return LineLayout() }
        // Nobody needs the same number twice. Where there are several accounts, they differ.
        let isTwice = { usage != nil && Reading.dollars($0) == (spending.account?.cost).map(Reading.dollars) }
        let month = spending.month.flatMap { isTwice($0) ? nil : $0 }
        var totals = [(Segment.Kind.today, spending.today, "today"), (.month, month, name(of: spending.monthBegins))]
            .compactMap { kind, dollars, period in
                dollars.map {
                    Segment(kind, after: ", ", [Run(Reading.dollars($0), .primary), Run(" \(period)", .quiet)])
                }
            }
        // Whoever reads them has to know that they are not about this session alone.
        if !totals.isEmpty {
            totals[0].separator = " / "
            totals[0].runs.insert(Run("all sessions: ", .quiet), at: 0)
        }
        let amount = Segment(atLeast + [Run(Reading.dollars(cost), .primary)])
        return LineLayout(
            left: [Segment.label("💰", "Cost"), amount] + period(besides: totals.first?.kind) + totals,
            right: consumption(of: ("This session", "Session"), activity?.tokensPerMinute, activity?.dollarsPerHour),
            details: [.owner, .month], dropOrder: [.today, .ownerAlone])
    }

    /// Whose the cost is, and since when it counts if that is not since the session has begun. Then the first can
    /// leave, and it is back when the totals have left, too.
    private func period(besides total: Segment.Kind?) -> [Segment] {
        let owner = [Run(" this session", .quiet)]
        guard let start = counted.start else { return [Segment(owner)] }
        let alone = total.map { Segment(.ownerAlone, owner).instead(of: $0) }
        return [Segment(.owner, owner), alone, Segment([Run(" " + since(start), .quiet)])].compactMap(\.self)
    }

    /// What the account has used this month and what it is going to be by the end of it, when nobody knows of any limits.
    /// Nil for all others.
    var usage: [Segment]? {
        guard limits.known.isEmpty, limits.awaited == nil, let used = spending.account,
            // Whoever has left out the cost does not want to see it here either.
            arrangement.shows(.limits), arrangement.shows(.cost)
        else { return nil }
        let amount = [Run(Reading.dollars(used.cost), .primary), Run(" \(name(of: used.begins))", .quiet)]
        return [Segment.label(LimitKind.icon, "Usage"), Segment(amount)] + outlook(from: used)
    }

    private func outlook(from used: CostLedger.Totals.Month) -> [Segment] {
        guard used.cost > 0, let month = calendar.dateInterval(of: .month, for: Date(timeIntervalSince1970: now))
        else { return [] }
        let elapsed = now - (used.since ?? month.start.timeIntervalSince1970)
        guard elapsed >= LimitPace.leastTime else {
            return [Segment(.hint, after: Gauge.dash, [Run("too early for an estimate", .quiet)])]
        }
        let total = used.cost + used.cost / elapsed * (month.end.timeIntervalSince1970 - now)
        // Small amounts with their cents, and never less than what is spent already.
        let estimate = total < 10 ? Reading.dollars(total) : Reading.roundDollars(total.rounded(.up))
        let amount = [Run("on track for ", .quiet), Run(estimate, .primary)]
        let lastDay = Reading.date(month.end - 1, calendar: calendar)
        return [
            Segment(.hint, after: Gauge.dash, amount), Segment(.resetTime, after: " ", [Run("by \(lastDay)", .quiet)]),
            Segment(.outlookBasis, after: " ", [Run("based on your average usage", .quiet)]),
        ]
    }

    private func name(of beginning: CostLedger.Totals.Beginning) -> String {
        switch beginning {
        case .month: "this month"
        case .day(let day): "since \(day.name)"
        case .moment(let time): since(time)
        }
    }

    /// Whose consumption it is comes first, because two lines below each other say it. In a narrow window it is said in
    /// fewer words.
    private func consumption(of owner: (long: String, short: String), _ tokens: Int?, _ dollars: Double?) -> [Segment] {
        guard let tokens else { return [] }
        let rate = { (owner: String, unit: String) in
            [
                Run.icon("⚡", .label), Run("\(owner): ", .label), Run(Reading.tokens(tokens), .primary),
                Run(unit, .quiet),
            ]
        }
        let cost = dollars.map {
            Segment(after: ", ", [Run(Reading.dollars($0), .primary), Run(" an hour", .quiet)])
        }
        return [
            Segment(.tokens, rate(owner.long, " tokens/min")),
            Segment(rate(owner.short, "/min")).instead(of: .tokens), cost,
        ].compactMap(\.self)
    }
}

// MARK: - What is going on elsewhere, and what was used here

extension StatusLayout {
    /// What all sessions on this Mac do together.
    var everywhere: LineLayout {
        guard let all = activity?.everywhere else { return LineLayout() }
        let label = Segment.label("🌐", "All sessions")
        guard all.sessions > 1 else {
            return LineLayout(left: [label, Segment([Run("only this one is open", .quiet)])])
        }
        var left = [
            label, Segment([Run("\(all.sessions)", .primary), Run(" open", .quiet)]),
            Segment(.working, after: ", ", [Run("\(all.working) at work", .quiet)]),
        ]
        if all.agentsRunning > 0 {
            let agents = " agent\(all.agentsRunning == 1 ? "" : "s") running"
            left.append(Segment(after: ", ", [Run("\(all.agentsRunning)", .primary), Run(agents, .quiet)]))
        }
        return LineLayout(
            left: left, right: consumption(of: ("All sessions", "All"), all.tokensPerMinute, all.dollarsPerHour),
            details: [.working])
    }

    /// The skills and tools that Claude has used itself.
    var used: LineLayout {
        guard let activity else { return LineLayout() }
        var left = [Segment.label("🧰", "Skills used")]
        guard activity.isSaved else { return LineLayout(left: left + [Self.unknown]) }
        guard let totals = activity.totals else {
            // A long conversation is counted in the background when it is seen for the first time.
            return LineLayout(left: left + [Segment([Run("counting…", .quiet)])])
        }
        if totals.skills.isEmpty {
            left.append(Segment([Run("none yet", .quiet)]))
        } else {
            // The most used ones say what the session is about.
            let names = totals.skills.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
            left.append(Segment([Run(names.prefix(5).joined(separator: ", "), .primary, .sentence)]))
            if names.count > 5 { left.append(Segment([Run(" and \(names.count - 5) more", .quiet)])) }
        }
        return LineLayout(
            left: left, right: tools(in: totals, activity), rightDetails: [.lookups, .withoutAgents, .period, .edits])
    }

    private func tools(in totals: ConversationTotals, _ activity: Activity) -> [Segment] {
        let uses = { (kind: Segment.Kind?, tools: [String], name: String) -> [Segment] in
            let count = tools.reduce(0) { $0 + (totals.tools[$1] ?? 0) }
            let noun = " \(name)\(count == 1 ? "" : "s")"
            return count == 0
                ? [] : [Segment(kind, after: ", ", [Run(Reading.count(count), .primary), Run(noun, .quiet)])]
        }
        var segments =
            uses(nil, ["Bash", "PowerShell"], "command")
            + uses(.edits, ["Edit", "MultiEdit", "NotebookEdit", "Write"], "edit")
            + uses(.lookups, ["WebSearch", "WebFetch"], "web lookup")
        guard !segments.isEmpty else { return [Segment([.icon("🔧"), Run("no commands yet", .quiet)])] }
        // The first one stays, whatever it is.
        segments[0].runs.insert(.icon("🔧"), at: 0)
        segments[0].kind = nil
        // All of the conversation counts here. That has to be said when the other numbers only go back to a restart.
        let start = counted.start == nil ? nil : activity.began
        let period = start.map(since) ?? "in this session"
        segments.append(Segment(start == nil ? .period : nil, [Run(" " + period, .quiet)]))
        if activity.agentsRunning + activity.agentsDone + activity.agentsFailed > 0 {
            segments.append(Segment(.withoutAgents, after: ", ", [Run("without agents", .quiet)]))
        }
        return segments
    }
}
