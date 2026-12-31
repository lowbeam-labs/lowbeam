/// A part of a line that is shown or left out as a whole.
struct Segment: Equatable {
    /// What can leave a line that is too long.
    enum Kind: Equatable {
        case changes, files, lines, ahead, behind, worktree, pullRequest, checks, agent
        /// Words that say more clearly what these lines are, and what the numbers of commits are.
        case notCommitted, commits
        /// A pull request with something wrong with it, what else is wrong, and what its review says beside that.
        case problem, otherProblem, review
        case workTime
        /// What an arrival goes by, what that means, and that it takes longer than others did.
        case basis, basisDetail, lateness
        case bar, contextSize, autoCompact, modelWindow, growth, compactions
        /// A verdict that asks for nothing, and what it goes by.
        case outlook, outlookBasis
        case paceBasis, resetTime, resetClock
        /// What all of a limit comes to, where else something is said about limits, and that it is they that are
        /// updated.
        case whole, hint, limits
        case today, month
        /// That something counts since the session has begun, as most things do, and that it is about this session,
        /// also where nothing stands beside it that is about others.
        case period, owner, ownerAlone
        /// What was used less often than the rest, and who has not used it.
        case edits, lookups, withoutAgents
        case working
        case tokens
    }

    /// The width of the longest label. All of them take it, so that what is behind them stands below each other.
    private static let labelColumns = 15
    /// How much of that is an icon.
    private static let iconColumns = 3

    /// Nil for what stays as long as anything does.
    var kind: Kind?
    /// What stands between it and the segment before it.
    var separator: String
    var runs: [Run]
    /// What has to be gone before this one is shown, in its place.
    var standsInFor: Kind?
    /// How wide it is at least because it says what is behind it. Nil for everything else.
    private var labelWidth: Int?

    init(_ kind: Kind?, after separator: String = "", _ runs: [Run]) {
        self.kind = kind
        self.separator = separator
        self.runs = runs
    }

    init(after separator: String = "", _ runs: [Run]) {
        self.init(nil, after: separator, runs)
    }

    /// What a line is about, with an icon in front of it.
    static func label(_ icon: String, _ text: String, _ tone: Tone = .label, link: Link? = nil) -> Segment {
        var segment = Segment([.icon(icon, tone, link: link), Run(text, tone, link: link)])
        segment.labelWidth = labelColumns
        return segment
    }

    /// The same in words alone.
    var withoutIcons: Segment {
        var segment = self
        segment.runs.removeAll(where: \.isIcon)
        segment.labelWidth = labelWidth.map { $0 - Self.iconColumns }
        return segment
    }

    func instead(of kind: Kind) -> Segment {
        var segment = self
        segment.standsInFor = kind
        return segment
    }

    func width(nameLimit: Int, isFirst: Bool) -> Int {
        runs.reduce(gap(isFirst: isFirst)) { sum, run in
            let width = TextWidth.of(run.text)
            return sum + (run.cut == nil ? width : min(width, nameLimit))
        }
    }

    /// What stands before it. Behind a label, nothing has to set it apart.
    func separator(after former: Segment) -> String { former.labelWidth != nil ? "" : separator }

    /// The space behind it. Only at the beginning of a line there is something to stand below.
    func gap(isFirst: Bool) -> Int {
        guard let labelWidth else { return 0 }
        return 1 + (isFirst ? max(0, labelWidth - runs.reduce(0) { $0 + TextWidth.of($1.text) }) : 0)
    }

    /// Which run can be made shorter. There is one at most.
    var flexible: Int? { runs.firstIndex { $0.cut != nil } }

    mutating func shorten(to columns: Int) {
        guard let flexible else { return }
        let text = runs[flexible].text
        runs[flexible].text = runs[flexible].cut == .name ? text.shortened(to: columns) : text.abridged(to: columns)
    }
}
