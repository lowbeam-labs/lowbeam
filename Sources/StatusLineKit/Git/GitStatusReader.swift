import Foundation

/// The git status of a directory, asked for at most once every five seconds per session and directory. When git takes
/// longer than a refresh can wait, it is asked in the background from then on, until it is fast enough again.
struct GitStatusReader {
    private struct Look: Codable {
        /// When a refresh has last asked git, whether or not it answered in time.
        var at: Date
        /// When git has last said where the branch and the files are, and how many lines there are.
        var statusAt: Date
        var linesAt: Date
        /// Nil outside a repository, and until git has answered once.
        var status: GitStatus?
        /// Nil as long as git was fast enough each time.
        var pause: Pause?

        init(at now: Date) { (at, statusAt, linesAt) = (now, now, now) }
    }

    /// For how long nobody asks git in the background again.
    private struct Pause: Codable {
        var since: Date
        var length: TimeInterval
        /// Whether git was too slow at the last look, after it has been at work in the background.
        var isTooSlow: Bool
    }

    /// For both commands, which run at the same time, because in a large repository each takes a while.
    static let timeout: Duration = .milliseconds(300)
    /// The same in the background.
    static let patience: Duration = .seconds(25)
    /// By then, git has said something there or never will.
    private static let lostAfter: TimeInterval = 30
    /// In a large repository, git is at work in the background for a tenth of the time at most. What it says there is
    /// valid until it says something new, even if it needs all of its time.
    private static let restFactor = 10.0
    static let freshness: TimeInterval = 5
    /// What git has said longer ago than this can be wrong by now, so it is not shown any longer.
    static let validity: TimeInterval = 300

    var cache: Cache
    /// What git says about a directory when it has so much time, for a session that was started in another one: where
    /// the branch and the files are, and how many lines there are.
    var changes: (_ directory: String, _ start: String?, _ timeout: Duration) -> [CommandResult] = {
        guard GitProgram.isThere() else { return [.notStarted, .notStarted] }
        // What is missing in a repository stays missing: nobody waits for a server here, or wants to sign in for that.
        setenv("GIT_NO_LAZY_FETCH", "1", 1)
        return GitCommands.changes(in: $0, startedIn: $1, within: $2)
    }
    /// Where HEAD is, without asking git.
    var head: (_ directory: String) -> GitStatus.Head? = GitStatus.Head.init(around:)
    /// Has git asked in the background.
    var ask: (_ directory: String, _ session: SessionReference) -> Void

    func status(of directory: String, for session: SessionReference, now: Date) -> GitStatus? {
        let key = key(directory, session)
        let last: Look? = cache.value(for: key)
        if let last, !now.isOver(Self.freshness, since: last.at) { return last.status }

        // Git that is stopped at every look never comes to an end: macOS needs seconds to find it when Xcode is new,
        // and in a very large repository it needs them itself. So after each time in the background it has one try.
        let answers =
            last?.pause?.isTooSlow == true
            ? [.timedOut, .timedOut] : changes(directory, session.start, Self.timeout)
        // Read only now, because git can have said something in the background meanwhile.
        var look = cache.value(for: key) ?? Look(at: now)
        look.at = now
        add(answers, in: directory, to: &look, at: now)
        let isTooSlow = answers.contains(.timedOut)
        if isTooSlow, look.pause.map({ now.isOver($0.length, since: $0.since) }) ?? true {
            look.pause = Pause(since: now, length: Self.lostAfter, isTooSlow: true)
            cache.store(look, for: key) { ask(directory, session) }
        } else {
            look.pause?.isTooSlow = isTooSlow
            cache.store(look, for: key)
        }
        return look.status
    }

    /// Asks git with more time than a refresh has, for the next look.
    func update(_ directory: String, for session: SessionReference, now: () -> Date) {
        let key = key(directory, session)
        let start = now()
        var answers = changes(directory, session.start, Self.patience)
        let end = now()
        guard var look: Look = cache.value(for: key) else { return }
        // What a refresh has got meanwhile is newer.
        let isNewer = { (time: Date) in start < time && time <= end }
        if isNewer(look.statusAt) { answers[0] = .timedOut }
        if isNewer(look.linesAt) { answers[1] = .timedOut }
        add(answers, in: directory, to: &look, at: end)
        // When it seems to have taken longer than it can, the Mac has slept.
        let duration = min(max(0, end.timeIntervalSince(start)), Self.patience / .seconds(1))
        look.pause = Pause(since: end, length: Self.restFactor * duration, isTooSlow: false)
        cache.store(look, for: key)
    }

    private func key(_ directory: String, _ session: SessionReference) -> String {
        "git\n\(session.session ?? "")\n\(directory)"
    }

    /// Takes what git has said at a time. Where it was too slow, what it has said before stands for as long as that is
    /// valid.
    private func add(_ answers: [CommandResult], in directory: String, to look: inout Look, at now: Date) {
        if answers[0].isSuccess { look.statusAt = now }
        if answers[1].isSuccess { look.linesAt = now }
        if now.isOver(Self.validity, since: look.statusAt) {
            look.status = look.status.map { GitStatus(head: $0.head, lines: $0.lines) }
        }
        if now.isOver(Self.validity, since: look.linesAt) { look.status?.lines = nil }
        look.status = status(from: answers, in: directory, after: look.status)
    }

    private func status(from results: [CommandResult], in directory: String, after known: GitStatus?) -> GitStatus? {
        var status: GitStatus
        switch results[0] {
        case .finished(succeeded: true, let output):
            guard let said = GitStatus(porcelain: output) else { return nil }
            status = said
        // Outside a repository there is no branch. In one that takes git too long, that git cannot work with, or that
        // it is not asked about, the branch is still right, and the changes are the last known ones.
        case let failure:
            guard let head = head(directory) else { return failure == .timedOut ? known : nil }
            status = GitStatus(head: head, changes: known?.changes)
            if head == known?.head {
                (status.commit, status.ahead, status.behind) = (known?.commit, known?.ahead, known?.behind)
            }
        }
        switch results[1] {
        case .finished(succeeded: true, let output): status.lines = LineCount(numstat: output)
        case .timedOut: if status.head == known?.head { status.lines = known?.lines }
        // As long as there is no commit, there is nothing to compare with.
        case .finished, .notStarted: break
        }
        return status
    }
}
