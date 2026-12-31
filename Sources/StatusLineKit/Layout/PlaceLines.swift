// MARK: - Where am I

extension StatusLayout {
    /// The project and its branch. The pull request of the branch is here when there is no room for a line of its own.
    func place(withPullRequest hasPullRequest: Bool) -> LineLayout {
        var left = [Self.folder(placeName, link: input.repository?.link)]
        if let git { left += branch(git) }
        if let worktree = input.worktree { left.append(Self.named(.worktree, "🌳", "Worktree", worktree)) }
        if hasPullRequest { left += pullRequestInShort }
        if let agent = input.agent { left.append(Self.named(.agent, "🤖", "Agent", agent)) }
        // What is wrong stays the longest, and so does that there are files that are not committed.
        return LineLayout(
            left: left, right: model, details: [.commits, .notCommitted, .files, .lines, .ahead, .checks],
            dropOrder: [.pullRequest, .agent, .worktree, .changes, .otherProblem, .problem, .behind])
    }

    private static func named(_ kind: Segment.Kind, _ icon: String, _ word: String, _ name: String) -> Segment {
        Segment(kind, after: divider, [.icon(icon, .label), Run("\(word): ", .label), Run(name, .primary, .name)])
    }

    private var model: [Segment] {
        guard let model = input.model else { return [] }
        let name = Segment([.icon("🧠", .model), Run(model, .model, .name)])
        return [name] + (input.effort.map { [Segment(after: " ", [Run("(\($0) effort)", .quiet)])] } ?? [])
    }

    static func folder(_ name: String, link: Link? = nil) -> Segment {
        Segment([.icon("📁", .label), Run(name, .label, .name, link: link)])
    }

    private var placeName: String {
        let name = input.repository?.name ?? Self.name(ofDirectory: input.directory, home: home)
        return repoNames[name] ?? name
    }

    static func name(ofDirectory path: String, home: String?) -> String {
        if path == home { return "~" }
        return path.split(separator: "/").last.flatMap { String($0).displayable } ?? "/"
    }

    private func branch(_ git: GitStatus) -> [Segment] {
        let name =
            switch git.head {
            case .branch(let name): name
            case .detached(let commit): "detached at \(commit)"
            }
        var details = git.changes.map { segments(for: $0, git.lines) } ?? []
        // The first thing behind the name is set apart from it.
        if let first = details.firstIndex(where: { $0.standsInFor == nil }) { details[first].separator = Gauge.dash }
        details += Self.commits(
            .ahead, git.ahead, "not pushed", .state(.good), after: details.isEmpty ? Gauge.dash : ", ")
        details += Self.commits(
            .behind, git.behind, "not pulled", .state(.critical), after: details.isEmpty ? Gauge.dash : ", ")
        return [Segment(after: "  ", [.icon("🌿", .branch), Run(name, .branch, .name)])] + details
    }

    /// Those that only one side has. Where there is little room, it goes without saying that they are commits.
    private static func commits(
        _ kind: Segment.Kind, _ count: Int?, _ words: String, _ tone: Tone, after separator: String
    ) -> [Segment] {
        guard let count, count > 0 else { return [] }
        let number = Reading.count(count)
        return [
            Segment(.commits, after: separator, [Run("\(number) commit\(count == 1 ? "" : "s") \(words)", tone)]),
            Segment(kind, after: separator, [Run("\(number) \(words)", tone)]).instead(of: .commits),
        ]
    }

    /// What is not committed. Where there is no room for that, a star stands for it.
    private func segments(for changes: GitStatus.Changes, _ lines: LineCount?) -> [Segment] {
        guard !changes.isEmpty else { return [Segment(.changes, [Run("everything committed", .state(.good))])] }
        let star = Segment([Run("*", .state(changes.unstaged > 0 ? .warning : .good))]).instead(of: .changes)
        // A conflict is to be seen however narrow the window is.
        let conflicts = Self.count(nil, changes.conflicts, "in conflict", .state(.critical))
        return [
            conflicts == nil ? star : nil, conflicts,
            Self.count(.changes, changes.staged, "staged", .state(.good)),
            Self.count(.changes, changes.unstaged, "unstaged", .state(.warning)),
            Self.difference(.files, LineCount(added: changes.added, removed: changes.deleted), "file"),
            lines.flatMap { Self.difference(.lines, $0, "line") },
            // The lines that Claude has written are not the same.
            lines?.isEmpty == false ? Segment(.notCommitted, after: " ", [Run("not committed", .quiet)]) : nil,
        ].compactMap(\.self)
    }

    /// Nil when there are none.
    private static func count(_ kind: Segment.Kind?, _ count: Int, _ words: String, _ tone: Tone) -> Segment? {
        guard count > 0 else { return nil }
        return Segment(kind, after: ", ", [Run("\(Reading.count(count)) \(words)", tone)])
    }

    /// What was added and what was taken away, such as "+212 −48 lines". Nil when there is neither.
    static func difference(_ kind: Segment.Kind?, _ count: LineCount, _ noun: String) -> Segment? {
        guard !count.isEmpty else { return nil }
        let parts = [("+", count.added, Tone.added), ("−", count.removed, .removed)].filter { $0.1 > 0 }
        let runs = parts.map { [Run("\($0.0)\(Reading.count($0.1))", $0.2)] }.joined(separator: [Run(" ", .quiet)])
        let words = " \(noun)\(count.added + count.removed == 1 ? "" : "s")"
        return Segment(kind, after: ", ", runs + [Run(words, .quiet)])
    }
}

// MARK: - What is on its way from there

extension StatusLayout {
    var pullRequest: LineLayout {
        guard let pullRequest = input.pullRequest else { return LineLayout() }
        let lines = pullRequestDetails?.lines.flatMap { Self.difference(.lines, $0, "line") }
        let label = Segment.label("🔀", name(of: pullRequest), link: pullRequest.link)
        let review = review(of: pullRequest) ?? Run("open", .quiet)
        let conflict = conflict.map { Segment(after: ", ", [$0]) }
        guard let checks else {
            return LineLayout(left: [label, Segment([review]), conflict, lines].compactMap(\.self), details: [.lines])
        }
        let words = Run(checks.words, .state(checks.level))
        let count = checks.count.map { [Run($0, .state(checks.level))] } ?? []
        // What is wrong stays longer than what the review says, also where there is no room for a right side.
        let isWrong = checks.level == .critical
        return LineLayout(
            left: [label, Segment(isWrong ? .review : nil, [review]), conflict, lines].compactMap(\.self),
            leftAlone: !isWrong
                ? nil
                : [label, Segment([words] + count), conflict, Segment(.review, after: ", ", [review]), lines]
                    .compactMap(\.self),
            right: [Segment([.icon(checks.icon), words])] + (count.isEmpty ? [] : [Segment(count)]),
            details: [.lines, .review])
    }

    /// The same as a part of another line, with what is wrong right behind its name.
    private var pullRequestInShort: [Segment] {
        guard let pullRequest = input.pullRequest else { return [] }
        let name = [.icon("🔀"), Run(name(of: pullRequest), .primary, link: pullRequest.link)]
        let checks = checks.map { Run($0.words, .state($0.level)) }
        let states = [checks, conflict, review(of: pullRequest)].compactMap(\.self)
        let problems = states.filter { $0.tone == .state(.critical) }
        // When nothing is wrong, the review matters most.
        let all = problems + states.reversed().filter { !problems.contains($0) }
        let first = all.first.map { [Run(" ", .quiet), $0] } ?? []
        return [Segment(problems.isEmpty ? .pullRequest : .problem, after: Self.divider, name + first)]
            + all.dropFirst().map { Segment(problems.contains($0) ? .otherProblem : .checks, after: ", ", [$0]) }
    }

    private func name(of pullRequest: StatusInput.PullRequest) -> String {
        (pullRequest.isMergeRequest ? "MR !" : "PR #") + "\(pullRequest.number)"
    }

    /// In the colors that Claude Code has for it, too:
    /// https://code.claude.com/docs/en/interactive-mode#pr-review-status
    private func review(of pullRequest: StatusInput.PullRequest) -> Run? {
        switch pullRequest.review {
        // Of one on GitLab, Claude Code only says whether it can be merged.
        case .approved where pullRequest.isMergeRequest: Run("can be merged", .state(.good))
        case .pending where pullRequest.isMergeRequest: Run("cannot be merged yet", .state(.warning))
        case .approved: Run("approved", .state(.good))
        case .pending: Run("waiting for review", .state(.warning))
        case .changesRequested: Run("changes requested", .state(.critical))
        case .draft: Run("draft", .quiet)
        case nil: nil
        }
    }

    private var conflict: Run? {
        pullRequestDetails?.hasConflicts == true ? Run("has conflicts", .state(.critical)) : nil
    }

    /// Nil when there are none, or when nobody knows.
    private var checks: (icon: String, words: String, count: String?, level: Level)? {
        guard let checks = pullRequestDetails?.checks, checks.total > 0 else { return nil }
        if checks.failed > 0 { return ("❌", "CI failing", " (\(checks.failed) of \(checks.total))", .critical) }
        if checks.pending > 0 {
            return ("🟡", "CI running", " (\(checks.total - checks.pending) of \(checks.total) done)", .warning)
        }
        return ("✅", "CI passing", nil, .good)
    }
}
