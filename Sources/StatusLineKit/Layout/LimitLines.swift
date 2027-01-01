// MARK: - Will I hit a limit before it resets, and can I trust the numbers

extension StatusLayout {
    /// One line for each limit.
    var usageLimits: [LineLayout] {
        let known = LimitKind.allCases.compactMap { kind in limits.known[kind].map { (kind, $0) } }
        let (sides, isWarning) = health(in: known.count)
        guard !known.isEmpty else {
            guard let left = usage ?? noLimits else { return [] }
            return [LineLayout(left: left, right: sides.first ?? [], details: [.outlookBasis, .resetTime, .hint])]
        }
        return known.enumerated().map { index, limit in
            // That the numbers cannot be trusted matters more than all but how much is used, and when that is too much.
            let others: [Segment.Kind] = [.paceBasis, .resetTime, .whole, .outlook, .bar]
            let isPressing = isWarning && index == 0
            return LineLayout(
                left: segments(for: limit.1, limit.0), right: index < sides.count ? sides[index] : [],
                rightDetails: [.limits], details: [.resetClock, .outlookBasis] + (isPressing ? others : []),
                dropOrder: isPressing ? [] : others)
        }
    }

    /// That nobody knows of any, and who can tell. Nil where there is no session.
    private var noLimits: [Segment]? {
        let (text, hint): (String, String)
        switch limits.awaited {
        case .answer: (text, hint) = ("not known yet", "the next answer will tell")
        case .usage: (text, hint) = ("not known yet", "Claude Code is looking them up")
        case nil where activity != nil: (text, hint) = ("none reported", "see /usage")
        case nil: return nil
        }
        return [
            Segment.label(LimitKind.icon, "Limits"), Segment([Run(text, .quiet)]),
            Segment(.hint, after: Gauge.dash, [Run(hint, .quiet)]),
        ]
    }

    private func segments(for reading: LimitReadings.Reading, _ kind: LimitKind) -> [Segment] {
        guard case .open(let limit, let trend) = reading else {
            return [Segment.label(LimitKind.icon, kind.label), Segment([Run("has reset", .quiet)])]
        }
        let pace = LimitPace(
            percentage: limit.percentage, start: kind.start(of: limit), resetsAt: limit.resetsAt,
            trend: trend, now: now)
        let percentage = Reading.percentage(limit.percentage)
        let (level, verdict) = verdict(on: pace, percentage)
        let gauge = Gauge(
            icon: LimitKind.icon, label: kind.label, percentage: percentage,
            whole: limit.dollars.map(Reading.roundDollars), level: level,
            shades: Tone.limit, verdict: verdict)
        var segments = gauge.segments
        if let basis = basis(of: pace) {
            segments.append(
                Segment(level == .good ? .outlookBasis : .paceBasis, after: " ", [Run("based on \(basis)", .quiet)]))
        }
        return segments + reset(at: limit.resetsAt, after: gauge.detailSeparator)
    }

    private func verdict(on pace: LimitPace, _ percentage: Int) -> (Level, String?) {
        let isNearlyOut = percentage >= Gauge.criticalPercentage
        return switch pace {
        case .reached: (.critical, "limit reached")
        case .runsOut(let seconds, _):
            (isNearlyOut ? .critical : .warning, "runs out in \(Reading.duration(seconds: seconds))")
        // It never comes to all of it, or the limit would run out.
        case .lasts(let share, _): (.good, "on track for \(min(99, Reading.percentage(share)))%")
        case .tooEarly where isNearlyOut, .unknown where isNearlyOut: (.critical, "nearly used up")
        case .tooEarly: (.good, "too early for an estimate")
        case .unused: (.good, "less than 1% used")
        case .unknown: (.good, nil)
        }
    }

    /// What an estimate goes by, because an average and the last hour can be far apart.
    private func basis(of pace: LimitPace) -> String? {
        switch pace {
        case .lasts(_, .average(let start)), .runsOut(_, .average(let start)):
            "your average usage \(since(start))"
        case .lasts(_, .lately(let seconds)), .runsOut(_, .lately(let seconds)):
            // In steps of five minutes, so that it does not change with every look.
            seconds >= 50 * 60 ? "your last hour" : "your last \(Int(clamping: seconds / 300) * 5) minutes"
        case .unknown, .unused, .tooEarly, .reached: nil
        }
    }

    private func reset(at time: Double?, after separator: String) -> [Segment] {
        guard let time else { return [] }
        return [
            Segment(.resetTime, after: separator, [Run("resets in \(Reading.duration(seconds: time - now))", .quiet)]),
            Segment(.resetClock, after: " ", [Run("(\(clock(time)))", .quiet)]),
        ]
    }

    /// Usage data that is older than this is worth a warning.
    private static let staleness = 1800.0

    /// Whether the API answers and how fast, and how old what it has said about the limits is: for one line, or one
    /// below the other for several. It also says whether that is worth a warning.
    private func health(in lines: Int) -> (sides: [[Segment]], isWarning: Bool) {
        guard let activity else { return ([], false) }
        // Where nobody tells of limits, there is still a last answer.
        let isAboutLimits = !limits.known.isEmpty
        let updated = limits.updatedAt ?? activity.lastAnswer
        // Where there is little room, it goes without saying that the limits are meant.
        let age = { (time: String, icon: String?, tone: Tone) -> [Segment] in
            let segment = { (kind: Segment.Kind?, words: String) in
                Segment(kind, after: ", ", (icon.map { [.icon($0)] } ?? []) + [Run("\(words) \(time)", tone)])
            }
            return isAboutLimits
                ? [segment(.limits, "limits updated"), segment(nil, "updated").instead(of: .limits)]
                : [segment(nil, "answered")]
        }
        let sides = { (state: [Segment], speed: Double?) -> [[Segment]] in
            let speed = speed.map { [Segment(after: ", ", [Run("\(Reading.elapsed($0)) per answer", .quiet)])] } ?? []
            guard let updated else { return [state + speed] }
            return lines > 1
                ? [state + speed, age(clock(updated), "🔄", .quiet)]
                : [state + age(clock(updated), nil, .quiet) + speed]
        }
        if let trouble = activity.trouble {
            let state = [
                Segment([.icon("🔴"), Run(Self.words(for: trouble.error), .state(.critical))]),
                Segment(after: " ", [Run("at \(clock(trouble.time))", .state(.critical))]),
            ]
            return (sides(state, nil), true)
        }
        guard let updated else { return ([[Segment([.icon("⚪"), Run("no answer yet", .quiet)])]], false) }
        guard now - updated < Self.staleness else {
            // Only what is said about the limits can be wrong by now.
            let time = "\(Reading.duration(seconds: now - updated)) ago"
            return ([isAboutLimits ? age(time, "🟡", .state(.warning)) : age(time, "⚪", .quiet)], isAboutLimits)
        }
        let state =
            silence(of: activity).map { [.icon("⚪"), Run("no answer for \(Reading.duration(seconds: $0))", .primary)] }
            ?? [.icon("🟢"), Run("API ok", .primary)]
        return (sides([Segment(state)], activity.latency), false)
    }

    /// For how many seconds Claude has waited for an answer, when that is far longer than usual. Then nobody knows
    /// whether the API is all right. Nil while a tool is at work, or nothing is.
    private func silence(of activity: Activity) -> Double? {
        guard case .thinking(let since) = activity.work else { return nil }
        let silence = now - max(since, activity.lastAnswer ?? since)
        return silence > max(120, 3 * (activity.latency ?? 0)) ? silence : nil
    }

    /// The errors of https://code.claude.com/docs/en/hooks#stopfailure-input
    static func words(for error: String) -> String {
        switch error {
        // Of the plan, of a company, or of so many requests in a minute.
        case "rate_limit": "limit reached"
        case "authentication_failed", "cloud_credential_error": "not signed in"
        case "oauth_org_not_allowed": "access not allowed"
        case "account_on_hold": "account on hold"
        case "billing_error": "billing problem"
        case "invalid_request": "request refused"
        case "model_not_found": "model not found"
        case "server_error": "API error"
        case "max_output_tokens": "answer too long"
        default: "request failed"
        }
    }
}
