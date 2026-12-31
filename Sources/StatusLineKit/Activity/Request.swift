/// What the user has asked for last, from the message to the answer. All times are in seconds since 1970.
struct Request: Codable, Equatable {
    enum Ending: String, Codable {
        case completed
        /// By the user, or because the program was closed.
        case interrupted
        /// By an error of the API.
        case stopped
    }

    /// When Claude has begun with it: with the message, or with the last report of something that was started for it.
    private(set) var began: Double?
    /// When the user has asked for it. Nil when that is in a part of the conversation that nobody has read.
    private(set) var asked: Double?
    /// Nil while it goes on.
    private(set) var ended: Double?
    /// How it has ended.
    private(set) var ending = Ending.completed
    /// Whether agents were still at work when it ended. Then it goes on with what they report.
    private(set) var hasAgents = false
    /// For how many seconds since it has begun Claude could not go on: a question had to be answered, a usage limit had
    /// to reset, or the Mac was asleep. Nil when it always could.
    private(set) var idle: Double?
    /// The questions that wait for the user, by the IDs of the tools that have asked them. Nil before the first one.
    private var questions: Set<String>?
    /// Since when at least one of them does.
    private var isAskingSince: Double?
    /// The ID of the last answer in it.
    private var answer: String?
    /// When the user has asked for what something in the background was started for, by its ID.
    private var launches: [String: Double] = [:]
    /// Whether something was left out before what is followed here.
    private var isAfterGap = false
    /// Whether it may have begun in that.
    private(set) var isCut = false
    /// When Claude Code last went on with it after a usage limit.
    private(set) var continued: Double?

    init(isAfterGap: Bool = false) {
        self.isAfterGap = isAfterGap
    }

    /// Says how long the one before took when it was done and another one begins with this.
    @discardableResult
    mutating func follow(_ moment: ConversationLines.Moment) -> Completion? {
        let former = (began: began, completion: completion)
        switch moment {
        case .prompt(let time): begin(at: time, asked: time)
        case .input(let time, let toolUse):
            goOn(at: time, asked: time)
            toolUse.map { noteAnswer(to: $0, at: time) }
        case .toolUse(let id, let label, let time):
            goOn(at: time, asked: time)
            if label == ToolLabel.question { noteQuestion(id, at: time) }
        case .answer(let answer):
            // Its parts come one after the other, and with the last one it is there.
            if answer.id != self.answer { goOn(at: answer.time, asked: answer.time) }
            self.answer = answer.id
            if answer.isLast { (ended, ending) = (answer.time, .completed) }
        case .report(let sources, let time):
            if hasAgents { ended = nil }
            // Whoever nobody has seen begin was most likely started for the last one, unless that was in the gap.
            goOn(at: time, asked: sources.compactMap { launches[$0] }.first ?? (isAfterGap ? nil : asked ?? time))
        case .end(let ending, let time, let agents):
            if ended == nil { (ended, self.ending) = (time, ending) }
            hasAgents = agents > 0
        case .launch(let id, _, _):
            if let asked { launches.note(asked, for: id) }
        // It only begins when nothing else goes on.
        case .round(_, let time): begin(at: time, asked: time)
        case .resumption(let time):
            ended = nil
            goOn(at: time, asked: time)
        case .continuation(let time): goOnAfterLimit(at: time)
        case .nap(let start, let end):
            // Whoever waits for an answer from the user waits all the same. The agents that it goes on with sleep, too.
            if began != nil, ended == nil || hasAgents, isAskingSince == nil {
                idle = (idle ?? 0) + max(0, end - start)
            }
        // Whoever compacts a conversation has not asked for anything yet, and an end is told of in a report.
        case .compaction, .landing, .rest, .schedule, .due, .unscheduling, .opening, .dropping, .pause, .pauseCalledOff,
            .refusal:
            break
        }
        return began == former.began ? nil : former.completion
    }

    /// When it is over, this is another one. What was started for an earlier message still belongs to that.
    private mutating func goOn(at time: Double, asked: Double?) {
        if began == nil, isAfterGap {
            begin(at: time, asked: nil)
            isCut = true
        } else if began == nil || ended != nil {
            begin(at: time, asked: asked)
        }
    }

    private mutating func begin(at time: Double, asked: Double?) {
        let former = self
        self = Request(isAfterGap: former.isAfterGap)
        (began, self.asked, launches) = (time, asked, former.launches)
    }

    // MARK: Breaks in it

    /// Nobody has asked for anything else, so it is still the same one.
    private mutating func goOnAfterLimit(at time: Double) {
        if began == nil {
            goOn(at: time, asked: time)
        } else {
            if let ended { idle = (idle ?? 0) + max(0, time - ended) }
            (ended, questions, isAskingSince) = (nil, nil, nil)
        }
        continued = time
    }

    private mutating func noteQuestion(_ id: String, at time: Double) {
        if isAskingSince == nil { isAskingSince = time }
        questions = (questions ?? []).union([id])
    }

    /// Several questions can wait at the same time, and with the last answer the break is over.
    private mutating func noteAnswer(to id: String, at time: Double) {
        questions?.remove(id)
        guard questions?.isEmpty == true, let start = isAskingSince else { return }
        idle = (idle ?? 0) + max(0, time - start)
        isAskingSince = nil
    }

    // MARK: How long it takes

    /// For how many seconds Claude has worked on it by then. Nil when it has not begun.
    func seconds(at time: Double) -> Double? { began.map { max(0, time - $0 - (idle ?? 0)) } }

    /// Nil as long as it is not done, and when nobody has seen all of it. A hook, a goal or the end of a usage limit
    /// can still send Claude on with it.
    var completion: Completion? {
        guard let ended, ending == .completed, !hasAgents, !isCut else { return nil }
        return seconds(at: ended).map { Completion(began: began, ended: ended, seconds: $0) }
    }

    /// The same from its beginning, when it is cut and somebody has read what was before. `former` is the last one in
    /// that.
    func joined(to former: Request) -> Request {
        guard isCut else { return self }
        var former = former
        // That Claude Code went on with it is the first thing that was seen of it.
        if let continued, continued == began { former.follow(.continuation(time: continued)) }
        // One that was over is another one, and nobody has asked for this one.
        guard former.began != nil, former.ended == nil else { return self }
        var whole = self
        (whole.began, whole.asked, whole.isCut) = (former.began, former.asked, false)
        if let idle = former.idle { whole.idle = idle + (self.idle ?? 0) }
        return whole
    }
}
