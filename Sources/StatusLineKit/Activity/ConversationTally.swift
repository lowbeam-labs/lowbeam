import Foundation

/// Keeps count of what the files of a session say. They can have gigabytes, so each look only reads what has been added
/// since the last one.
struct ConversationTally: Codable, Equatable {
    private struct ToolUse: Codable, Equatable {
        var id: String
        var label: String
        var time: Double
    }

    private struct Size: Codable, Equatable {
        var time: Double
        var tokens: Int
    }

    /// Over how many seconds the use of tokens is averaged. In less time there may be no answer at all.
    static let span = 300.0
    private static let hour = 3600.0
    /// How many answers say how long one takes.
    private static let latencyCount = 10
    private static let countLimit = 200
    private static let breakLimit = 100
    /// A Mac that was asleep for less than so many seconds does not matter.
    private static let shortestNap = 60.0
    /// How much of the end of a file is read at the first look, and at most at any other one. An agent has less to say.
    private static let reach: (first: UInt64, later: UInt64) = (4 << 20, 32 << 20)
    private static let agentReach: (first: UInt64, later: UInt64) = (256 << 10, 4 << 20)

    /// The file of the conversation.
    private(set) var main: String
    /// When the conversation has begun. Nil when nobody could read that.
    private(set) var began: Double?
    /// How far each file has been read.
    private var ends: [String: UInt64] = [:]
    /// The answers of the last minutes, in the conversation and in its agents.
    private var answers: [ConversationLines.Answer] = []
    /// Where in the conversation the totals begin. What was before that has to be counted elsewhere.
    private(set) var beginning: UInt64 = 0
    private(set) var totals = ConversationTotals()
    /// What Claude has counted lately, the newest last.
    private(set) var counts: [Count] = []

    /// How large the context was with the answers of the last hour, since it was compacted.
    private var sizes: [Size] = []
    /// How long the last answers took, in seconds.
    private var latencies: [Double] = []
    private var lastAnswer: ConversationLines.Answer?
    /// The tools that are at work.
    private var toolUses: [ToolUse] = []
    /// When anything happened last in the conversation.
    private(set) var lastActivity: Double?
    /// When Claude has last been given something to go on with, and the same for its last answer.
    private var lastInput: Double?
    private var answeredInput: Double?
    private(set) var request = Request()
    /// When the last request was done whose time was told. Nil before the first one.
    private var lastTold: Double?
    /// What Claude Code waits for before it goes on by itself.
    private(set) var pause: Pause?
    /// When Claude was last refused because of a usage limit. Nil before the first time.
    private var refused: Double?
    /// When Claude had nothing to do, the newest last. Nil before the first time. Of too many, the shortest are
    /// forgotten.
    private(set) var breaks: [Break]?
    /// When the Mac was asleep, the newest last. Nil before the first time.
    private var naps: [Break]?
    /// For how many seconds in all it was by the last of them, since it was started. Nil before the first look.
    private var asleep: Double?
    /// What was left to itself in the background and has not ended yet, by its ID, and when it was.
    private var inBackground: [String: Double]?
    /// The same as the request for each agent, by its file.
    private var agentRequests: [String: Request] = [:]
    private(set) var commands = CommandClock()
    private(set) var rounds = RoundClock()
    /// When things in the background have come to their end, by their IDs.
    private(set) var landings: [String: Double] = [:]
    /// When Claude or a teammate has taken steps off the list, by their IDs.
    private(set) var dropped: [String: Double] = [:]
    /// When one of them has last taken up a step or put it back, by their IDs. Nil before the first time.
    private(set) var opened: [String: Double]?

    init(of main: String) {
        self.main = main
    }

    // MARK: Reading

    /// Reads what is new in the files of the agents that are at work. One that is done is read once more.
    mutating func read(agents: [String], now: Double) {
        for file in Set(agents + ends.keys).subtracting([main]).sorted() {
            if let part = part(of: file, within: Self.agentReach) {
                let lines = ConversationLines(part.lines)
                answers += Self.answers(in: lines)
                for moment in lines.moments {
                    agentRequests[file, default: Request()].follow(moment)
                    followSteps(moment)
                }
            } else if !agents.contains(file) {
                (ends[file], agentRequests[file]) = (nil, nil)
            }
        }
        // An answer is in the file once for each of its parts, and a fork begins with a copy of the conversation.
        var seen: Set<String> = []
        answers = answers.filter { $0.time > now - Self.span && seen.insert($0.id).inserted }
        sizes.removeAll { $0.time <= now - Self.hour }
    }

    /// Reads what is new in the conversation, and says which requests and which commands are done since the last look.
    /// Claude Code names times by the clock of the Mac. `asleep` is for how many seconds that was asleep since it was
    /// started, and `former` when somebody has looked before.
    mutating func read(
        in calendar: Calendar, asleep: Double = 0, after former: Double? = nil, now: Double = 0
    ) -> (requests: [Completion], commands: [Completion]) {
        // A file that has become shorter is another one.
        if let end = ends[main], let facts = FileFacts(of: main), facts.size < end {
            self = ConversationTally(of: main)
        }
        if began == nil { began = ConversationLines.beginning(of: main) }
        let known = ends[main]
        let part = part(of: main, within: Self.reach)
        let lines = ConversationLines(part?.lines ?? Data())
        let napped = naps(until: asleep, after: former, now: now, beside: lines.moments)
        guard part != nil || !napped.isEmpty else { return ([], []) }
        // Where something was skipped, the count begins anew, and nobody knows what is still going on from before.
        if let part, part.start != known {
            (beginning, totals, toolUses, pause) = (part.start, ConversationTotals(), [], nil)
            request = Request(isAfterGap: part.start > 0)
        }
        answers += Self.answers(in: lines)
        totals.add(lines.totals)
        counts = (counts + Count.all(in: lines.texts)).suffix(Self.countLimit)
        var moments = lines.moments
        for nap in napped {
            let place = moments.firstIndex { $0.time ?? 0 > nap.began } ?? moments.endIndex
            moments.insert(.nap(from: nap.began, until: nap.ended), at: place)
        }
        var (done, ended): ([Completion], [Completion]) = ([], [])
        for moment in moments {
            ended += commands.follow([moment])
            if let request = follow(moment, calendar) { done.append(request) }
        }
        latencies = latencies.suffix(Self.latencyCount)
        let requests = (done + [request.completion].compactMap(\.self)).filter { $0.ended != lastTold }
        lastTold = requests.last?.ended ?? lastTold
        let commands = ended.map { command in
            var command = command
            command.seconds -= napping(from: command.ended - command.seconds, to: command.ended)
            return command
        }
        return (requests, commands)
    }

    /// When the Mac was asleep since the last look, by how long it was in all. While something has happened, it was
    /// not: it can have finished an answer before that, or have been awake for a moment in between.
    private mutating func naps(
        until asleep: Double, after former: Double?, now: Double, beside moments: [ConversationLines.Moment]
    ) -> [Break] {
        // After a new start of the Mac, the count begins anew.
        guard let known = self.asleep, asleep >= known else {
            self.asleep = asleep
            return []
        }
        var rest = asleep - known
        guard rest >= Self.shortestNap else { return [] }
        self.asleep = asleep
        let start = former ?? now - rest
        let times = [start] + moments.compactMap(\.time).filter { start < $0 && $0 < now }.sorted() + [now]
        var found: [Break] = []
        for (start, end) in zip(times, times.dropFirst()).sorted(by: { $0.1 - $0.0 > $1.1 - $1.0 }) {
            let length = min(rest, end - start)
            guard length >= Self.shortestNap else { break }
            found.append(Break(began: start, ended: start + length, isIdle: true))
            rest -= length
        }
        found.sort { $0.began < $1.began }
        naps = ((naps ?? []) + found).suffix(Self.breakLimit)
        return found
    }

    /// For how many seconds between these moments the Mac was asleep.
    func napping(from start: Double, to end: Double) -> Double { (naps ?? []).seconds(from: start, to: end) }

    /// What a file has more than at the last look, or as much of the end as anybody needs. Nil when there is no whole
    /// line.
    private mutating func part(of file: String, within reach: (first: UInt64, later: UInt64)) -> LineReader.Part? {
        guard let size = FileFacts(of: file)?.size else { return nil }
        let known = ends[file].flatMap { $0 > size ? nil : $0 }
        let reach = known == nil ? reach.first : reach.later
        var from = known ?? 0
        let isCut = size - from > reach
        if isCut { from = size - reach }
        guard size > from, let part = LineReader.read(file, from: from, to: size, isWithinLine: isCut) else {
            // In the middle of a line, there is no place to go on from.
            if !isCut { ends[file] = from }
            return nil
        }
        ends[file] = part.end
        return part
    }

    private static func answers(in lines: ConversationLines) -> [ConversationLines.Answer] {
        lines.moments.compactMap { if case .answer(let answer) = $0 { answer } else { nil } }
    }

    // MARK: Following what happens

    /// Says how long the request before took when another one begins.
    private mutating func follow(_ moment: ConversationLines.Moment, _ calendar: Calendar) -> Completion? {
        followBreaks(moment, calendar)
        followSteps(moment)
        let former = request.follow(moment)
        switch moment {
        case .input(let time, let toolUse?):
            toolUses.removeAll { $0.id == toolUse }
            (lastInput, lastActivity) = (time, time)
        // Nobody says anything else before all tools have answered. One that has not was cut off.
        case .prompt(let time), .input(let time, nil), .report(_, let time), .round(_, let time), .resumption(let time),
            .continuation(let time):
            (toolUses, lastInput, lastActivity) = ([], time, time)
        case .answer(let answer): follow(answer)
        case .toolUse(let id, let label, let time):
            toolUses.append(ToolUse(id: id, label: label, time: time))
            lastActivity = time
        case .end: toolUses = []
        case .compaction(let time): (sizes, lastInput) = ([], time)
        case .landing(let task, _, let time): landings.note(time, for: task)
        case .launch, .rest, .schedule, .due, .unscheduling, .opening, .dropping, .pause, .pauseCalledOff, .refusal,
            .nap:
            break
        }
        rounds.follow(moment)
        return former
    }

    /// They are in the files of everybody who works on the list, and those are not read in the order of time.
    private mutating func followSteps(_ moment: ConversationLines.Moment) {
        switch moment {
        case .opening(let step, let time):
            let latest = max(time, opened?[step] ?? time)
            if opened == nil { opened = [:] }
            opened?.note(latest, for: step, limit: StepList.limit)
        case .dropping(let step, let time):
            let latest = max(time, dropped[step] ?? time)
            dropped.note(latest, for: step, limit: StepList.limit)
        default: break
        }
    }

    /// A break ends when the user asks for something or answers a question, or when Claude goes on after a pause or an
    /// error. Before anything else that it goes on with, something was still at work in the background.
    private mutating func followBreaks(_ moment: ConversationLines.Moment, _ calendar: Calendar) {
        switch moment {
        case .prompt(let time):
            // A turn without an end was cut off: what is sent while one goes on is in lines of another kind.
            noteBreak(since: idlePause ?? request.ended ?? lastActivity, until: time)
            pause?.isInterrupted = true
        case .continuation(let time):
            noteBreak(since: idlePause ?? request.ended ?? lastActivity, until: time)
            pause = nil
        case .pause(let reason, let end, let time):
            noteBreak(since: idlePause, until: time)
            pause = Pause(for: reason, began: time, until: end, calendar: calendar)
        case .pauseCalledOff: pause = nil
        case .refusal(let time):
            refused = time
            guard pause?.isInterrupted == true else { return }
            pause?.began = time
            pause?.isInterrupted = false
        case .answer: if pause?.isInterrupted == true { pause = nil }
        case .report(let sources, let time):
            noteBreak(since: idlePause ?? stopped, until: time, isReported: !sources.isEmpty)
            // Another try for a goal begins with one.
            if pause?.reason == .retry { pause = nil }
        case .round(_, let time): noteBreak(since: idlePause ?? stopped, until: time)
        case .input(let time, let toolUse?):
            let question = toolUses.first { $0.id == toolUse && $0.label == ToolLabel.question }
            noteBreak(since: question?.time, until: time)
        case .launch(let id, _, let time):
            if inBackground == nil { inBackground = [:] }
            inBackground?.note(time, for: id)
        case .landing(let id, _, _), .rest(let id): inBackground?[id] = nil
        case .nap(let start, let end): add(Break(began: start, ended: end, isIdle: true))
        default: break
        }
    }

    /// Since when a pause has kept Claude from working, unless there was an answer all the same.
    private var idlePause: Double? {
        pause.flatMap { $0.isInterrupted || lastAnswer?.time ?? 0 > $0.began ? nil : $0.began }
    }

    /// When an error has ended the last request, if one has.
    private var stopped: Double? { request.ending == .stopped ? request.ended : nil }

    /// `isReported` says that something in the background has ended it.
    private mutating func noteBreak(since start: Double?, until end: Double, isReported: Bool = false) {
        guard let start, start < end else { return }
        // A usage limit stops the agents, too, and then only commands can go on.
        let isLimited = pause.map { $0.reason == .limit && $0.began == start } ?? false || refused == start
        let isIdle =
            isLimited
            ? !commands.isAtWork(after: start)
            : !isReported && inBackground?.isEmpty ?? true && !request.hasAgents
        add(Break(began: start, ended: end, isIdle: isIdle))
    }

    private mutating func add(_ new: Break) {
        var new = new
        var all = breaks ?? []
        while let joined = all.last.flatMap({ new.joined(to: $0) }) {
            new = joined
            all.removeLast()
        }
        all.append(new)
        if all.count > Self.breakLimit, let shortest = all.indices.min(by: { all[$0].length < all[$1].length }) {
            all.remove(at: shortest)
        }
        breaks = all
    }

    /// Its parts come one after the other, and with the last one it is there. A tool can have answered before that.
    private mutating func follow(_ answer: ConversationLines.Answer) {
        let isNew = answer.id != lastAnswer?.id
        (lastAnswer, lastActivity) = (answer, answer.time)
        if isNew {
            toolUses = []
            answeredInput = lastInput
            sizes.append(Size(time: answer.time, tokens: answer.context))
        }
        guard let answeredInput, answer.time > answeredInput else { return }
        if !isNew { _ = latencies.popLast() }
        latencies.append(answer.time - answeredInput - napping(from: answeredInput, to: answer.time))
    }

    // MARK: What it says

    /// Nil before the first message.
    var work: CurrentWork? {
        if let ended = request.ended { return .waiting(since: ended) }
        guard request.began != nil else { return nil }
        guard let last = toolUses.last else { return lastInput.map { .thinking(since: awake($0)) } }
        if last.label == ToolLabel.question { return .question(since: last.time) }
        return .tool(last.label, others: toolUses.count - 1, since: awake(last.time))
    }

    /// When something would have begun that has gone on for as long as this without the sleep of the Mac: nothing goes
    /// on then.
    func awake(_ time: Double) -> Double { time + napping(from: time, to: .infinity) }

    /// When the last answer was there, if nothing has followed it. Nil when a tool is at work for it.
    var lastWord: Double? { toolUses.isEmpty && lastActivity == lastAnswerTime ? lastAnswerTime : nil }

    /// How an agent has ended, as its file tells it. Its last word counts some seconds later, because a hook tells of
    /// it, too. Of an interruption, none does.
    func ending(of agent: String, now: Double) -> Request.Ending? {
        guard let request = agentRequests[agent], let ended = request.ended else { return nil }
        return request.ending == .interrupted || now - ended > 30 ? request.ending : nil
    }

    /// A conversation that has only begun has had less time for them.
    func tokensPerMinute(now: Double) -> Int {
        let tokens = answers.filter { $0.time > now - Self.span }.reduce(0) { $0 + Double($1.tokens) }
        return Int(clamping: tokens / max(60, min(began.map { now - $0 } ?? Self.span, Self.span)) * 60)
    }

    /// How long an answer takes on average, in seconds.
    var latency: Double? { latencies.isEmpty ? nil : latencies.reduce(0, +) / Double(latencies.count) }

    /// When there was an answer last, in the conversation.
    var lastAnswerTime: Double? { lastAnswer?.time }

    /// By how many tokens the context grows in a second, or nil when that is too little to go by.
    func contextGrowth(now: Double) -> Double? {
        guard let first = sizes.first, let last = sizes.last, now - first.time >= 600, last.tokens > first.tokens else {
            return nil
        }
        return Double(last.tokens - first.tokens) / (now - first.time)
    }
}
