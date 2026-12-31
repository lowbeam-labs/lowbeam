import Foundation

/// Knows what GitHub says about a pull request, and has it looked up again for as long as a session shows it.
struct PullRequestDesk {
    /// The last commit there, as far as a working tree knows.
    private struct Head: Codable {
        var commit: String
        /// The one before that, and when this one came. Nil for the first that somebody has seen.
        var former: String?
        var since: Date?

        /// Whether its checks may not have begun yet.
        func isNew(at now: Date) -> Bool { since.map { !now.isOver(startup, since: $0) } ?? false }
    }

    private struct Entry: Codable {
        var askedAt: Date
        /// How often it was asked since GitHub has last said something. Nil before the first time.
        var unanswered: Int?
        /// When that was, and what it has said.
        var answeredAt: Date?
        var details: PullRequestDetails?
        /// By the folders of the working trees: one can be behind another.
        var heads: [String: Head] = [:]
    }

    static let timeout: Duration = .seconds(30)
    /// While some checks are running or about to begin, and when none is: then not much changes without a new commit.
    private static let pace: TimeInterval = 60
    private static let calmPace: TimeInterval = 300
    /// Without an answer, it takes longer each time until it is asked again, and so long at most: there may be no
    /// network yet, but also no such program, or nobody who has signed in.
    private static let patience: TimeInterval = 900
    /// All checks have begun so long after a commit has come there.
    private static let startup: TimeInterval = 600
    /// What GitHub has said longer ago than this can be wrong by now, so it is not shown any longer.
    private static let validity: TimeInterval = 3600

    var cache: Cache
    /// Has it looked up in the background.
    var ask: (_ address: String) -> Void

    /// `commit` is the last one there, as far as the working tree around a directory knows. Nil when it cannot know, or
    /// nobody has asked it yet.
    func details(
        of pullRequest: StatusInput.PullRequest, in directory: String, commit: String?, now: Date
    ) -> PullRequestDetails? {
        guard !pullRequest.isMergeRequest, let address = pullRequest.link?.address else { return nil }
        let known = entry(of: address, now: now)
        var entry = known ?? Entry(askedAt: now)
        var isDue = known == nil || now.isOver(Self.wait(after: entry, now: now), since: entry.askedAt)
        let tree = WorkingTree(around: directory)?.folder.path ?? directory
        let former = entry.heads[tree]?.commit
        let isNew = commit != nil && commit != former
        if isNew, let commit {
            // So many do not show the same one at a time: the others have gone.
            if entry.heads.count >= 10 { entry.heads = [:] }
            entry.heads[tree] = Head(commit: commit, former: former, since: former.map { _ in now })
            // What the checks have said was about another one.
            if entry.details?.commit != commit {
                entry.details?.checks = nil
                isDue = true
            }
        }
        if isDue {
            entry.askedAt = now
            entry.unanswered = (entry.unanswered ?? 0) + 1
            cache.store(entry, for: key(address)) { ask(address) }
        } else if isNew {
            cache.store(entry, for: key(address))
        }
        return entry.details
    }

    private static func wait(after entry: Entry, now: Date) -> TimeInterval {
        if let unanswered = entry.unanswered, unanswered > 0 {
            return min(pace * pow(2, Double(min(unanswered, 10) - 1)), patience)
        }
        let isStarting = entry.heads.values.contains { $0.isNew(at: now) }
        return isStarting || (entry.details?.checks?.pending ?? 0) > 0 ? pace : calmPace
    }

    /// Looks it up, for the next look. The program ends with an error when a check has failed, which is an answer, too.
    /// One that says nothing at all leaves everything as it is.
    func update(_ address: String, now: Date, run: (Command) -> CommandResult) {
        var answers: [Data] = []
        for command in [PullRequestDetails.checksCommand(address), PullRequestDetails.viewCommand(address)] {
            guard case .finished(_, let output) = run(command) else { return }
            answers.append(Data(output))
        }
        var details = PullRequestDetails(checks: answers[0], view: answers[1])
        guard details != PullRequestDetails() else { return }
        var entry = entry(of: address, now: now) ?? Entry(askedAt: now)
        // GitHub can be a moment behind what was pushed just now. Then this is about the commit before that.
        if let commit = details.commit, entry.heads.values.contains(where: { $0.former == commit && $0.isNew(at: now) })
        {
            details.checks = nil
        }
        (entry.details, entry.answeredAt) = (details.completed(with: entry.details), now)
        entry.unanswered = nil
        cache.store(entry, for: key(address))
    }

    private func entry(of address: String, now: Date) -> Entry? {
        var entry: Entry? = cache.value(for: key(address))
        if let answeredAt = entry?.answeredAt, now.isOver(Self.validity, since: answeredAt) { entry?.details = nil }
        return entry
    }

    private func key(_ address: String) -> String { "pull request\n\(address)" }
}
