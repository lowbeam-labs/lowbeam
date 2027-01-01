import Foundation

/// Says what is going on in a session, from what the hooks have heard and from the files of the conversation, and what
/// all sessions do together.
struct ActivityDesk {
    /// What was counted in the first part of a conversation.
    private struct History: Codable {
        /// Where that part ends.
        var end: UInt64 = 0
        var totals = ConversationTotals()
        var request = Request()
        var commands = CommandClock()
    }

    /// Up to where a history was asked for.
    private struct Question: Codable {
        var end: UInt64
        var at: Date
    }

    /// How long nobody asks again for a history that has not come.
    private static let patience: TimeInterval = 600
    /// After so many bytes, what was counted is put away.
    private static let stage: UInt64 = 256 << 20
    /// An agent at work writes something at least once in so many seconds. Whoever has not was cut off.
    private static let silence = 3600.0

    /// Has to last for as long as a session can go on.
    var cache: Cache
    var board: PulseBoard
    /// How long requests took, and commands in the background.
    var requests: DurationLog
    var commands: DurationLog
    /// Whose clock the user goes by.
    var calendar: Calendar
    /// The ID of the process of Claude Code that wants to know. Two windows can have the same session open.
    var process: Int32
    /// When a process was started, in seconds since 1970. Nil when there is none with this ID.
    var processStart: (Int32) -> Double? = { RunningProgram(id: $0)?.start.timeIntervalSince1970 }
    /// For how many seconds the Mac was asleep since it was started.
    var asleep: () -> Double = { MacSleep.total }
    /// Has the first part of a conversation read in the background, because that can take a while.
    var ask: (_ session: String, _ file: String, _ end: UInt64) -> Void

    var record: SessionRecord { SessionRecord(cache: cache, start: processStart, asleep: asleep) }

    /// `goal` is what all of the work in this session comes to, as far as Claude has said it.
    func activity(of input: StatusInput, goal: Goal?, now: Date) -> Activity? {
        guard let session = input.session else { return nil }
        let time = now.timeIntervalSince1970
        let state = record.state(of: session)
        var window = state.window(of: process)
        let former = board.pulse(of: session, in: process)
        var activity = Activity()
        activity.trouble = window.trouble
        if let file = input.transcript, file.hasPrefix("/"), FileManager.default.fileExists(atPath: file) {
            let tally = tally(of: file, in: session, state, after: former?.time, now: now)
            let isLater = { (time: Double) in time > (tally.began ?? .infinity) + 60 }
            // A process that is younger than its conversation has taken it up again, whether or not a hook tells of
            // that. One from the future was started before the clock was set back.
            window.resumedAt =
                window.resumedAt ?? processStart(process).flatMap { isLater($0) && $0 <= time ? $0 : nil }
            describe(tally, in: session, state, window, goal, into: &activity, now: now)
            // Every process counts that for itself. After /clear, its hook and the first line come at the same time.
            activity.cacheCountedSince = window.resumedAt.flatMap { isLater($0) ? $0 : nil }
            if let duration = input.duration {
                activity.counted = CountBook(cache: cache).period(
                    of: session, lasting: duration, begun: tally.began, resumedAt: window.resumedAt,
                    isNew: former == nil, now: now)
            }
        } else {
            // The file comes with the first message.
            activity.isSaved = !input.hasAnswer
            activity.totals = ConversationTotals()
            count(state.atWork, into: &activity, now: time)
            activity.agentsFailed = state.stopped.count
        }
        // What the hooks have heard is there before it is in the file.
        if let counted = activity.totals?.compactions { activity.totals?.compactions = max(counted, state.compactions) }

        var pulse = Pulse(session: session, time: time)
        pulse.agentsRunning = activity.agentsRunning
        pulse.tokensPerMinute = activity.tokensPerMinute ?? 0
        pulse.isWorking = activity.work?.isActive ?? (activity.agentsRunning > 0)
        if let cost = input.cost { pulse.take(cost: cost, after: former) }
        activity.dollarsPerHour = pulse.dollarsPerHour
        activity.everywhere = board.add(pulse, in: process)
        return activity
    }

    private func tally(
        of file: String, in session: String, _ state: SessionRecord.State, after look: Double?, now: Date
    ) -> ConversationTally {
        let key = "tally\n\(session)"
        let former: ConversationTally? = cache.value(for: key)
        var tally =
            former.flatMap { $0.main == file ? $0 : nil } ?? ConversationTally(of: file)
        let done = tally.read(in: calendar, asleep: asleep(), after: look, now: now.timeIntervalSince1970)
        requests.add(done.requests, of: session)
        commands.add(done.commands, of: session)
        tally.read(
            agents: state.atWork.keys.compactMap(ConversationFiles(main: file).file), now: now.timeIntervalSince1970)
        if tally != former { cache.store(tally, for: key) }
        return tally
    }

    private func describe(
        _ tally: ConversationTally, in session: String, _ state: SessionRecord.State,
        _ window: SessionRecord.State.Window, _ goal: Goal?, into activity: inout Activity, now: Date
    ) {
        let time = now.timeIntervalSince1970
        activity.began = tally.began
        activity.tokensPerMinute = tally.tokensPerMinute(now: time)
        activity.latency = tally.latency
        activity.contextGrowth = tally.contextGrowth(now: time)
        activity.lastAnswer = tally.lastAnswerTime
        if let trouble = window.trouble, let answer = tally.lastAnswerTime, answer > trouble.time {
            activity.trouble = nil
        }
        let history = history(before: tally, in: session, at: now)
        activity.totals = history.map { history in
            var totals = history.totals
            totals.add(tally.totals)
            return totals
        }

        let files = ConversationFiles(main: tally.main)
        // Not every end reaches a hook, but an agent has a last word, too, and what the user stops is noted.
        let agents = state.atWork.filter { id, agent in
            if let landing = tally.landings[id], landing > agent.began ?? 0 { return false }
            let file = files.file(ofAgent: id)
            let lastSign = file.flatMap { FileFacts(of: $0) }?.changedAt
            // Whoever has written something since the session was taken up was taken over with it.
            if agent.isCutOff(at: time, processStart), lastSign ?? 0 <= window.resumedAt ?? .infinity { return false }
            guard let file else { return true }
            let silence = lastSign.map { time - $0 - tally.napping(from: $0, to: time) } ?? 0
            return silence <= Self.silence && tally.ending(of: file, now: time) == nil
        }
        count(agents, into: &activity, now: time, tally)
        let done = files.agents.subtracting(agents.keys)
        let failures = (activity.totals ?? tally.totals).failures.union(state.stopped)
        // Whoever is not at work, but of whom nobody has said that it has ended, was cut off.
        let isCut = { (id: String) in
            state.atWork[id] != nil && tally.landings[id] == nil
                && files.file(ofAgent: id).flatMap { tally.ending(of: $0, now: time) } != .completed
        }
        activity.agentsFailed = done.filter { failures.contains($0) || isCut($0) }.count
        activity.agentsDone = done.count - activity.agentsFailed

        // One that has begun before the tally is not known as long as nobody has looked there.
        let request = tally.request.isCut ? history.map { tally.request.joined(to: $0.request) } : tally.request
        let breaks = tally.breaks ?? []
        let steps = state.steps?.plan(
            since: request?.asked, opened: tally.opened ?? [:], dropped: tally.dropped, breaks: breaks, now: time)
        let counted = goal.flatMap { Plan(of: $0, tally.counts, without: breaks, since: request?.asked) }
        let situation = Situation(
            tally: tally, record: window, agents: Self.seconds(agents, at: time, tally),
            request: request,
            commandsBegan: (history?.commands.began ?? [:]).merging(tally.commands.began) { $1 },
            plans: [steps, counted].compactMap(\.self),
            past: [
                .request: requests.seconds(in: session), .agent: [state.agentTimes],
                .command: commands.seconds(in: session),
            ],
            calendar: calendar, now: time)
        activity.work = situation.work
        activity.arrival = situation.arrival
    }

    private func count(
        _ agents: [String: SessionRecord.State.Agent], into activity: inout Activity, now: Double,
        _ tally: ConversationTally? = nil
    ) {
        activity.agentsRunning = agents.count
        activity.longestAgent = Self.seconds(agents.filter { $1.began != nil }, at: now, tally).max()
    }

    /// For how many seconds each of them has been at work, but not while the Mac was asleep.
    private static func seconds(
        _ agents: [String: SessionRecord.State.Agent], at time: Double, _ tally: ConversationTally?
    ) -> [Double] {
        agents.values.map { agent in
            let began = agent.began ?? time
            return max(0, time - began - (tally?.napping(from: began, to: time) ?? 0))
        }
    }

    // MARK: What was before

    /// What was counted before the tally begins, or nil when that is not known yet.
    private func history(before tally: ConversationTally, in session: String, at now: Date) -> History? {
        guard tally.beginning > 0 else { return History() }
        if let history = history(of: session), history.end == tally.beginning { return history }
        let isWaiting = question(of: session).map { question in
            question.end == tally.beginning && !now.isOver(Self.patience, since: question.at)
        }
        let question = Question(end: tally.beginning, at: now)
        if isWaiting != true {
            cache.store(question, for: questionKey(session)) { ask(session, tally.main, tally.beginning) }
        }
        return nil
    }

    /// Reads the first part of a conversation, for the next look. Only one at a time does that for a session: it goes
    /// on when somebody has asked for more in the meantime, and whoever was started for that ends.
    func readHistory(of session: String, in file: String, before end: UInt64) {
        _ = try? FolderLock.holding(cache.folder(for: historyKey(session)), patience: .seconds(2)) {
            var end = end
            while extendHistory(of: session, in: file, to: end), let later = question(of: session)?.end,
                later > end
            {
                end = later
            }
        }
    }

    /// Reads what is missing. That can take minutes, so it is put away in stages. False when it does not come to the
    /// end.
    private func extendHistory(of session: String, in file: String, to end: UInt64) -> Bool {
        var history = history(of: session).flatMap { $0.end <= end ? $0 : nil } ?? History()
        var stored = history.end
        LineReader.forEachPart(of: file, from: history.end, to: end) { part in
            let lines = ConversationLines(part.lines)
            history.end = part.end
            history.totals.add(lines.totals)
            history.totals = history.totals.beginning
            requests.add(lines.moments.compactMap { history.request.follow($0) }, of: session)
            commands.add(history.commands.follow(lines.moments), of: session)
            if history.end == end || history.end - stored >= Self.stage {
                cache.store(history, for: historyKey(session))
                stored = history.end
            }
        }
        return history.end == end
    }

    private func history(of session: String) -> History? {
        cache.value(for: historyKey(session))
    }

    private func question(of session: String) -> Question? { cache.value(for: questionKey(session)) }

    private func questionKey(_ session: String) -> String { "asked for history\n\(session)" }

    private func historyKey(_ session: String) -> String { "history\n\(session)" }
}
