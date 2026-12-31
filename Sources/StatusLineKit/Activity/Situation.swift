import Foundation

/// How the work in a session stands: what goes on now, and when that is going to be done. Everything it goes by is
/// passed in. All times are in seconds since 1970.
struct Situation {
    /// So many seconds can lie between the start of a program and what is said to it on the same line.
    private static let startup = 5.0
    /// So many seconds after its time, a round that comes only once was called off.
    private static let courtesy = 60.0
    /// So many seconds after the end of a pause, Claude Code has gone on. When the Mac was asleep for long, it waits
    /// for the user instead.
    private static let restart = 300.0
    /// So many seconds something in the background is waited for that has nothing to compare it with. What takes longer
    /// can be a server, for example, and that has no end.
    private static let patience = 600.0

    /// What stands in the file of the conversation.
    var tally: ConversationTally
    /// What the hooks have heard in this window.
    var record: SessionRecord.State.Window
    /// For how many seconds each of the agents at work has been at it.
    var agents: [Double] = []
    /// The request at hand from its beginning. Nil when that was too long ago for the tally, and nobody has looked
    /// there yet.
    var request: Request?
    /// When commands have begun that go on in the background, by their IDs.
    var commandsBegan: [String: Double]
    /// How far the work is, by whatever says so.
    var plans: [Plan] = []
    /// How many seconds earlier ones took, in this session and in all.
    var past: [Arrival.Kind: [[Double]]] = [:]
    var calendar: Calendar
    var now: Double

    /// Nil before the first message.
    var work: CurrentWork? {
        // A turn that was going on when the program was closed does not go on by itself, but a schedule does.
        if let last = tally.lastActivity, let resumed = record.resumedAt, last < resumed - Self.startup {
            let end = tally.request.ended ?? last
            if let pause { return .paused(pause.reason, since: pause.began) }
            return rounds(after: end).isEmpty ? .waiting(since: end) : .scheduled(since: end)
        }
        guard let since = tally.request.ended ?? unseenEnd else { return tally.work }
        // Whatever else has news until then is only written down.
        if let pause { return .paused(pause.reason, since: pause.began) }
        // Between two turns, something can still be going on.
        if !agents.isEmpty { return .agents(since: tally.awake(since)) }
        guard isEndHeard else { return .waiting(since: since) }
        let commands = commands.awaited
        if let first = commands.first {
            return .background(first.label, others: commands.count - 1, since: tally.awake(since))
        }
        if !rounds(after: since).isEmpty { return .scheduled(since: since) }
        let others = background.filter { !$0.isCommand }
        return others.first.map { .background($0.label, others: others.count - 1, since: since) }
            ?? .waiting(since: since)
    }

    /// Nil before the first message.
    var arrival: Arrival? {
        switch work {
        case nil: nil
        case .waiting(let end):
            // What has no end was cut off.
            .over(
                tally.request.ended ?? unseenEnd == nil ? .interrupted : tally.request.ending, at: end,
                took: (request?.asked).map { max(0, end - $0) },
                paused: (request?.asked).map { (tally.breaks ?? []).seconds(from: $0, to: end) } ?? 0,
                unfinished: unfinished, beside: isEndHeard ? commands.others : [])
        case .question: .answer
        case .scheduled(let since):
            .round(rounds(after: since).compactMap(\.next).min { $0.time < $1.time })
        case .paused: .pause(until: pause?.end)
        case .background: .expected([commandsAtWork]) ?? .news
        // They can be at work together with commands, and then the last one counts.
        case .agents: planned ?? .expected([(.agent, agents, past[.agent] ?? []), commandsAtWork])
        // As long as nobody knows when it has begun, it is as old as what was read of it.
        case .tool, .thinking:
            planned
                ?? .expected([
                    (.request, [(request ?? tally.request).seconds(at: now) ?? 0], past[.request] ?? [])
                ])
        }
    }

    /// The pause after which Claude goes on by itself. It ends with the program.
    private var pause: Pause? {
        guard let pause = tally.pause, !pause.isInterrupted, pause.began > record.resumedAt ?? 0 else { return nil }
        // Where nobody can read when it ends, an answer shows that it has.
        guard let end = pause.end else { return tally.lastAnswerTime ?? 0 > pause.began ? nil : pause }
        return now > end + Self.restart ? nil : pause
    }

    /// When a turn has ended of which only the hook has heard: an answer can end in another way than most do, for
    /// example because Claude does not want to give it. Where something has followed it, the hook is late and tells of
    /// an earlier turn.
    private var unseenEnd: Double? {
        tally.lastWord.flatMap { record.turnEnded > $0 ? record.turnEnded : nil }
    }

    /// Whether a hook has told of the end of the last turn. Of one that was interrupted, none does.
    private var isEndHeard: Bool { tally.lastActivity.map { record.turnEnded >= $0 } ?? false }

    /// What was counted says most, and what was counted more often says it better.
    private var planned: Arrival? {
        plans.filter { $0.isAtHand(since: request?.asked, now: now) }
            .compactMap { plan in
                plan.secondsLeft(now: now).flatMap { left in
                    plan.secondsPerStep(now: now).map { (plan: plan, left: left, each: $0) }
                }
            }
            .max { $0.plan.pace.changes < $1.plan.pace.changes }
            .map { .expected(in: $0.left, .plan($0.plan, each: $0.each), $0.plan.level(now: now)) }
    }

    /// What the last request has not come to the end of.
    private var unfinished: Plan? {
        (request?.asked).flatMap { asked in plans.first { $0.isLeft(by: tally.request, asked: asked) } }
    }

    // MARK: In the background

    /// What was going on there when the last turn ended. The user can have stopped some of it since then, of which no
    /// hook hears.
    private var background: [BackgroundTask] {
        record.background.filter { task in task.id.map { tally.landings[$0] == nil } ?? true }
    }

    /// The commands there, and for how many seconds each has been going on. One that was started for this request is
    /// waited for at first, and any other only when earlier ones have taken as long.
    private var commands: (awaited: [(label: String, running: Double)], others: [String]) {
        background.filter(\.isCommand).reduce(into: ([], [])) { commands, command in
            let began = command.id.flatMap { commandsBegan[$0] }
            let running = began.map { max(0, now - $0 - tally.napping(from: $0, to: now)) }
            let isForThis = if let began, let asked = request?.asked { began >= asked } else { false }
            if let running,
                isForThis && running < Self.patience || Arrival.isKnown(running: running, past: past[.command] ?? [])
            {
                commands.awaited.append((command.label, running))
            } else {
                commands.others.append(command.label)
            }
        }
    }

    private var commandsAtWork: Arrival.Group {
        (.command, isEndHeard ? commands.awaited.map(\.running) : [], past[.command] ?? [])
    }

    // MARK: Rounds

    /// The schedules by which Claude goes on by itself after this moment, each with its next round. That is nil when
    /// nobody can say when it is.
    private func rounds(after end: Double) -> [(schedule: Schedule, next: Schedule.Round?)] {
        let resumed = record.resumedAt ?? 0
        return record.schedules.compactMap { schedule in
            let first = schedule.id.flatMap { tally.rounds.first[$0] }
            let last = schedule.id.flatMap { tally.rounds.last[$0] }
            if let id = schedule.id, tally.rounds.ended.contains(id) { return nil }
            // What comes only once is there again after a new start when it has a time that is still to come. Without
            // one, it was a loop that sets its own pace, and that is not. With the first turn after that, the hook says
            // it.
            if resumed > record.turnEnded, !schedule.isRecurring, first ?? 0 <= resumed { return nil }
            // While a usage limit was reached, none was kept for later.
            let start = tally.request.continued ?? tally.request.began ?? end
            let next = schedule.next(
                after: .init(first: first, last: last, resumed: record.resumedAt), or: start, calendar: calendar)
            if let next, !schedule.isRecurring, now > max(next.time, end) + Self.courtesy { return nil }
            return (schedule, next)
        }
    }
}
