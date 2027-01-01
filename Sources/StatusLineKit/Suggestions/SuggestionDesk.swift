import Foundation

/// Knows what to say about the next thing to build. A suggestion is for the codebase that a session works in or, where
/// there is no code, for what the session is about. The first one is asked for as soon as there is something to go by,
/// and another one whenever the session is compacted, or the user has built the one that is shown or does not want it.
package struct SuggestionDesk {
    /// How long to wait for another attempt after a run that failed, which is twice as long for every further one.
    static let patience: TimeInterval = 1800
    /// The same after one that had too little to go by: a session gets to its subject soon.
    static let eagerness: TimeInterval = 60

    /// The suggestion that a session shows.
    private struct Shown {
        var log: SuggestionLog
        var sentence: String
        /// Whether it is for the session, in a codebase that has none.
        var isStandIn: Bool
    }

    /// Where the logs of all codebases are.
    var folder: URL
    var home: String?
    /// Remembers what each session has asked for and shows, for as long as it can go on.
    var cache: Cache
    /// The ID of the process of Claude Code that shows it.
    var process: Int32
    /// Has a suggestion written, for the codebase or else for what the session is about.
    var ask: (_ codebase: Codebase?, _ reference: SessionReference) -> Void
    /// Whether it is clear yet who pays for it.
    var isPayerKnown = true

    func log(of codebase: Codebase) -> SuggestionLog {
        SuggestionLog(folder: folder.appending(path: codebase.root, directoryHint: .isDirectory))
    }

    /// For a session that works where there is no code.
    func log(ofSession session: String) -> SuggestionLog {
        SuggestionLog(folder: cache.folder(for: key("idea", session)))
    }

    func nextStep(for input: StatusInput, now: Date) -> NextStep {
        let codebase = Codebase(around: input.directory, startedIn: input.start, home: home)
        let shown = shown(for: codebase, in: input.session)
        guard let session = input.session else { return shown.map { .suggestion($0.sentence) } ?? .open }
        remember(codebase, of: session)
        if let shown, !shown.isStandIn { return .suggestion(shown.sentence) }
        let step = askForNext(for: codebase, in: session, input, now: now)
        return shown.map { .suggestion($0.sentence) } ?? step
    }

    /// As long as the codebase has never had one, the one for what the session is about is the best there is.
    private func shown(for codebase: Codebase?, in session: String?) -> Shown? {
        if let own = codebase.map(log), !own.sentences.isEmpty {
            return own.current.map { Shown(log: own, sentence: $0, isStandIn: false) }
        }
        guard let other = session.map(log(ofSession:)) else { return nil }
        return other.current.map { Shown(log: other, sentence: $0, isStandIn: codebase != nil) }
    }

    /// Takes what Claude Code tells its hook after a compaction. A subagent has a context of its own, which says
    /// nothing here.
    func compacted(_ event: HookEvent, startedIn start: String?, now: Date = Date()) {
        guard isPayerKnown, event.agent == nil, let directory = event.directory else { return }
        let codebase = Codebase(around: directory, startedIn: start, home: home)
        let log = codebase.map(log) ?? log(ofSession: event.session)
        guard !Self.isWaiting(after: log.miss, now: now) else { return }
        ask(codebase, SessionReference(session: event.session, transcript: event.transcript, start: start))
    }

    /// Whatever has failed would cost the same in every session, so all of them wait.
    private static func isWaiting(after miss: SuggestionLog.Miss?, now: Date) -> Bool {
        guard let miss, miss.reason == .failed else { return false }
        return !now.isOver(patience * pow(2, Double(min(miss.count, 10) - 1)), since: miss.at)
    }

    /// The suggestion that a session shows, or else the one for the codebase around a directory. Whatever is settled
    /// next is this one. Where there is none, it is worth waiting for one that is on its way, which `announce` can tell
    /// the user.
    package func newest(
        of session: String?, in directory: String, patience: Duration = .zero, announce: () -> Void = {}
    ) throws -> String {
        let codebase = codebase(of: session, in: directory)
        let logs = logs(of: codebase, session)
        Waiting.wait(patience, announce: announce) {
            shown(for: codebase, in: session) == nil
                && (logs.contains(where: \.isBeingWritten) || isStarting(for: codebase, in: session, now: Date()))
        }
        let newest = shown(for: codebase, in: session)?.sentence
        // None counts as well: what comes later is not what the session was told about.
        if let session { cache.store(newest ?? "", for: key("told", session)) }
        guard let newest else {
            if logs.contains(where: \.isBeingWritten) { throw Suggester.Failure.alreadyAsked }
            if logs.contains(where: { $0.miss?.reason == .failed }) { throw Suggester.Failure.hasFailed }
            throw logs.isEmpty ? Suggester.Failure.notInACodebase : Suggester.Failure.noneYet
        }
        return newest
    }

    /// Makes room for the next one, which is asked for at once. Building something can take long: when another one is
    /// shown by now than the one that the session was told about, that stays.
    package func settle(_ session: String, in directory: String, now: Date = Date()) throws {
        guard let shown = shown(for: codebase(of: session, in: directory), in: session) else {
            throw Suggester.Failure.noneYet
        }
        let told: String? = cache.value(for: key("told", session))
        guard told == nil || told == shown.sentence else { throw Suggester.Failure.isAnother }
        try shown.log.settle(shown.sentence, at: now)
    }

    /// Whether the next one was asked for only just now, or will be, because the last one is settled.
    private func isStarting(for codebase: Codebase?, in session: String?, now: Date) -> Bool {
        let logs = logs(of: codebase, session)
        let reasons = [session.flatMap { book.lastRequest(for: codebase?.root, in: $0) }] + logs.map { $0.settled?.at }
        return reasons.compactMap(\.self).max().map {
            RequestBook.isStarting(since: $0, lastWord: logs.compactMap { $0.miss?.at }.max(), now: now)
        } ?? false
    }

    private var book: RequestBook { RequestBook(cache: cache, name: "asked", process: process) }

    private func codebase(of session: String?, in directory: String) -> Codebase? {
        let root: String? = session.flatMap { cache.value(for: key("codebase", $0)) }
        return Codebase(around: root ?? directory, home: home)
    }

    private func logs(of codebase: Codebase?, _ session: String?) -> [SuggestionLog] {
        [codebase.map(log), session.map(log(ofSession:))].compactMap(\.self)
    }

    private func remember(_ codebase: Codebase?, of session: String) {
        let root = codebase?.root ?? ""
        let known: String? = cache.value(for: key("codebase", session))
        if root != known { cache.store(root, for: key("codebase", session)) }
    }

    /// Asks when there is something new to go by, and says how it stands.
    private func askForNext(
        for codebase: Codebase?, in session: String, _ input: StatusInput, now: Date
    ) -> NextStep {
        guard isPayerKnown else { return .postponed }
        let logs = logs(of: codebase, session)
        if logs.contains(where: \.isBeingWritten) { return .awaited }

        let miss = logs.compactMap(\.miss).max { $0.at < $1.at }
        let settled = logs.compactMap { $0.settled?.at }.max()
        let tokens = Self.tokensSaid(in: input)
        let outcome = book.ask(
            for: codebase?.root, in: session, tokens: tokens, lastWord: miss?.at, now: now,
            ifDue: { isDue(for: codebase, after: $0, miss, settled: settled, tokens: tokens, now: now) },
            run: { ask(codebase, input.reference) })
        switch (outcome, miss?.reason) {
        case (.underway(let request), _): return announcement(of: request, codebase)
        case (.postponed, _): return .postponed
        case (.idle, .tooLittle): return .open
        case (.idle, .failed): return .failed
        // A run that was announced and has left no word has never begun.
        case (.idle(let last), nil): return last.map { announcement(of: $0, codebase) } == .awaited ? .failed : .open
        }
    }

    private func isDue(
        for codebase: Codebase?, after last: RequestBook.Request?, _ miss: SuggestionLog.Miss?, settled: Date?,
        tokens: Int?, now: Date
    ) -> Bool {
        guard !Self.isWaiting(after: miss, now: now) else { return false }
        // With a clock that was set back, this would hold for every request until then.
        if let settled, settled <= now, let last, last.at < settled { return true }
        guard let tokens else {
            // Only just opened: the code can tell, if there is any. What one session has found out about it, no other
            // one has to pay for again.
            guard codebase != nil, last == nil else { return false }
            return miss.map { now.isOver(Self.patience, since: $0.at) } ?? true
        }
        // The first message says what a new project is going to be.
        guard let last, let former = last.tokens else { return true }
        guard tokens != former else { return false }
        guard miss?.reason != .failed else { return true }
        let wait = (miss == nil ? Self.patience : Self.eagerness) * pow(2, Double(min(last.count, 10) - 1))
        return now.isOver(wait, since: last.at)
    }

    private static func tokensSaid(in input: StatusInput) -> Int? {
        if let tokens = input.contextTokens, tokens > 0 { return tokens }
        // The first answer can take minutes, and the message is in the file at once.
        return input.transcript.map { URL(filePath: $0) }.map(Conversation.hasBegun) == true ? 0 : nil
    }

    /// In a folder that nothing marks, nobody knows yet whether there is any code.
    private func announcement(of request: RequestBook.Request, _ codebase: Codebase?) -> NextStep {
        codebase?.isMarked == false && request.tokens == nil ? .open : .awaited
    }

    private func key(_ purpose: String, _ session: String) -> String { "\(purpose)\n\(session)" }
}
