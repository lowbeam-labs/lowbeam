// MARK: - What is happening right now

extension StatusLayout {
    var work: LineLayout {
        let icon = Run.icon("💬")
        var left = input.sessionName.map { [Segment([icon, Run($0, .primary, .name)])] } ?? []
        guard let activity else { return LineLayout(left: left) }
        let right = agents(in: activity)
        // Nobody can say what goes on in a session that is not saved.
        guard activity.isSaved else { return LineLayout(left: left, right: right) }
        let (text, tone, time) = words(for: activity.work)
        let words = Run(text, tone, .sentence)
        left.append(left.isEmpty ? Segment([icon, words]) : Segment(after: Gauge.dash, [words]))
        if let time { left.append(Segment(.workTime, after: " ", [Run("(\(time))", .quiet)])) }
        return LineLayout(left: left, right: right, details: [.workTime])
    }

    private func words(for work: CurrentWork?) -> (text: String, Tone, time: String?) {
        let since = { (time: Double) in Reading.elapsed(now - time) }
        let and = { (others: Int) in others > 0 ? " and \(others) more" : "" }
        return switch work {
        case .tool(let label, let others, let time): (label + and(others), .model, since(time))
        case .thinking(let time): ("thinking", .model, since(time))
        case .background(let label, let others, let time):
            ("waiting for \"\(label)\"\(and(others))", .model, since(time))
        case .agents(let time): ("waiting for its agents", .model, since(time))
        case .scheduled(let time): ("waiting for the next round", .model, since(time))
        case .paused(.limit, let time): ("waiting for the limit to reset", .model, since(time))
        case .paused(.retry, let time): ("waiting to try again", .model, since(time))
        case .question(let time): (ToolLabel.question, .state(.warning), since(time))
        case .waiting(let time):
            ("waiting for you", .quiet, "since \(clock(time))")
        case nil: ("waiting for your first message", .quiet, nil)
        }
    }

    private func agents(in activity: Activity) -> [Segment] {
        let icon = Run.icon("👥")
        let (running, done, failed) = (activity.agentsRunning, activity.agentsDone, activity.agentsFailed)
        let ended = [(failed, "failed"), (done, "done")].filter { $0.0 > 0 }.map { "\(Reading.count($0.0)) \($0.1)" }
        guard running > 0 else {
            let text = ended.first.map { "agents: \($0)" } ?? "no agents yet"
            return [Segment([icon, Run(text, .quiet)])]
                + ended.dropFirst().map { Segment(after: ", ", [Run($0, .quiet)]) }
        }
        let time = activity.longestAgent.map { seconds in
            let words = running == 1 ? " for " : ", longest "
            return Segment([Run(words + Reading.elapsed(seconds), .quiet)])
        }
        return [Segment([icon, Run("\(running)", .primary), Run(" agent\(running == 1 ? "" : "s") running", .quiet)])]
            + [time].compactMap(\.self) + ended.map { Segment(after: ", ", [Run($0, .quiet)]) }
    }
}

// MARK: - When will it be done

extension StatusLayout {
    var arrival: LineLayout {
        guard let activity else { return LineLayout() }
        let left = activity.isSaved ? words(for: activity.arrival) : [Segment.label("🏁", "Done by"), Self.unknown]
        return LineLayout(left: left, right: soFar, details: [.basisDetail], dropOrder: [.basis, .lateness])
    }

    /// How long the session went on, and how much was written in that time.
    private var soFar: [Segment] {
        guard let duration = input.duration else { return [] }
        // Since then, the session can have been closed for a while.
        let wasClosed = counted.start.map { now - $0 - duration >= 60 } ?? false
        let icon = [Run.icon("🕐")] + (wasClosed ? [Run("open ", .quiet)] : [])
        let time = Segment(icon + atLeast + [Run(Reading.duration(seconds: duration), .primary)])
        let period = Segment(.period, [Run(" " + (counted.start.map(since) ?? "in this session"), .quiet)])
        // Beside the time at which Claude is done, a time alone would look like what is left of it.
        let short = wasClosed ? nil : Segment([Run(" open", .quiet)]).instead(of: .period)
        var lines = input.lines.flatMap { Self.difference(nil, $0, "line") }
        lines?.runs.append(Run(" written", .quiet))
        return [time, short, period, lines].compactMap(\.self)
    }

    /// What the numbers cover that Claude Code tells of.
    var counted: CountPeriod { activity?.counted ?? .session }

    /// Stands before such a number when something is missing in it.
    var atLeast: [Run] { counted == .incomplete ? [Run("at least ", .quiet)] : [] }

    /// What depends on the file of a conversation.
    static let unknown = Segment([Run("not known, as this session is not saved", .quiet)])

    /// Always with what says so, and in the color of how it stands.
    private func words(for arrival: Arrival?) -> [Segment] {
        let label = Segment.label("🏁", "Done by")
        switch arrival {
        case .expected(let seconds, let basis, let level):
            let time = "in \(Reading.duration(seconds: max(60, seconds)))"
            return [label, moment(now + seconds, time, level)] + Self.lateness(basis, level) + Self.segments(for: basis)
        case .over(let ending, let time, let duration, let paused, let unfinished, let others):
            let (icon, word, tone, words): (String, String, Level, String) =
                switch (ending, unfinished) {
                case (.completed, nil): ("✅", "Completed", .good, "took ")
                case (.completed, let plan?): ("🟡", "Paused", .warning, Self.words(for: plan) + ", after ")
                case (.interrupted, _): ("✋", "Interrupted", .warning, "after ")
                case (.stopped, _):
                    (
                        "❌", "Stopped", .critical,
                        (activity?.trouble).map { Self.words(for: $0.error) + ", after " } ?? "after "
                    )
                }
            let age = now - time < 60 ? Reading.elapsed(now - time) : Reading.duration(seconds: now - time)
            return [
                Segment.label(icon, word, .verdict(tone)), moment(time, "\(age) ago", tone),
                duration.map { Self.detail(words + Reading.elapsed($0)) },
                duration.flatMap { Self.share(of: $0, paused: paused) },
                others.first.map { first in
                    // Whoever reads that it is completed has to know this, too, however narrow the window is.
                    let more = others.count > 1 ? " and \(others.count - 1) more" : ""
                    return Segment(
                        after: ", ", [Run("still running: ", .quiet), Run(first + more, .primary, .sentence)])
                },
            ].compactMap(\.self)
        case .round(let round?):
            let delay = round.delay < 60 ? nil : "can begin up to \(Reading.duration(seconds: round.delay)) later"
            return [Segment.label("🔁", "Next round"), moment(of: round.time, .good)]
                + (delay.map { [Self.detail($0)] } ?? [])
        case .round(nil): return [label, Segment([Run("depends on the next round", .quiet)])]
        case .pause(let time):
            return [
                Segment.label("🟡", "Paused until", .verdict(.warning)),
                time.map { moment(of: $0, .warning) } ?? Segment([Run("the limit resets", .quiet)]),
                Self.detail("then it goes on by itself"),
            ]
        case .answer: return [label, Segment([Run("depends on your answer", .state(.warning))])]
        case .news: return [label, Segment([Run("depends on the next news from there", .quiet)])]
        case nil: return [label, Segment([Run("nothing to do yet", .quiet)])]
        }
    }

    /// When something begins by itself.
    private func moment(of time: Double, _ level: Level) -> Segment {
        moment(time, time > now ? "in \(Reading.duration(seconds: max(60, time - now)))" : "due now", level)
    }

    /// A time of day, and how far away it is.
    private func moment(_ time: Double, _ distance: String, _ level: Level) -> Segment {
        Segment([Run("\(clock(time)) (\(distance))", .state(level))])
    }

    private static func detail(_ text: String) -> Segment { Segment(.basis, after: Gauge.dash, [Run(text, .quiet)]) }

    /// Whoever reads that something took hours has to know when it was only waiting for most of them.
    private static func share(of duration: Double, paused: Double) -> Segment? {
        guard paused >= max(60, duration / 10) else { return nil }
        return Segment(.basisDetail, after: ", ", [Run("\(Reading.elapsed(paused)) of it paused", .quiet)])
    }

    /// What the color says, in words. Where there is hardly anything to compare with, nobody can say that.
    private static func lateness(_ basis: Arrival.Basis, _ level: Level) -> [Segment] {
        if case .guess(let comparison) = basis, comparison != .enough { return [] }
        let words: String? =
            switch level {
            case .good: nil
            case .warning: "slower than usual"
            case .critical: "much slower than usual"
            }
        return words.map { [Segment(.lateness, after: ", ", [Run($0, .state(level))])] } ?? []
    }

    private static func words(for plan: Plan) -> String {
        "\(Reading.count(plan.done)) of \(Reading.count(plan.total))" + (plan.unit.isEmpty ? "" : " \(plan.unit)")
            + " done"
    }

    private static func segments(for basis: Arrival.Basis) -> [Segment] {
        let (words, more): (String, String?) =
            switch basis {
            case .plan(let plan, let each): (words(for: plan), Reading.pace(each))
            // Similar are those that had taken as long as this one so far.
            case .similar(let kind, let count, let all):
                ("\(count) of \(all) similar \(kind.rawValue)s took no longer", nil)
            case .guess(.enough): ("a rough guess", nil)
            case .guess(let comparison): ("a rough guess", "as there is \(comparison) to compare with yet")
            }
        return [detail(words)] + (more.map { [Segment(.basisDetail, after: ", ", [Run($0, .quiet)])] } ?? [])
    }
}
