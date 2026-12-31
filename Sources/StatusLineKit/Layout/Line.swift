/// How pressing something is.
enum Level: CaseIterable {
    /// Nothing to do.
    case good
    /// Act soon.
    case warning
    /// Act now.
    case critical
}

/// What a piece of text means. Only the renderer decides how a meaning looks.
enum Tone: Hashable {
    /// Says what the text after it is, or where we are.
    case label
    /// A value.
    case primary
    /// A detail that can wait.
    case quiet
    case model
    case branch
    /// What has come and what has gone, such as lines of code.
    case added, removed
    /// How pressing the state of something is.
    case state(Level)
    /// The same for a label that says it.
    case verdict(Level)
    /// How pressing a limit is, in shades of its own: the limits stand right below the context, and one look has to do
    /// to tell the two apart.
    case limit(Level)
}

struct Run: Equatable {
    /// How a text that can be made shorter is cut.
    enum Cut {
        /// In the middle: both ends of a name say which one it is.
        case name
        /// After a word.
        case sentence
    }

    var text: String
    var tone: Tone
    /// Nil for a text that stays whole.
    var cut: Cut?
    var link: Link?
    /// Whether it only is an icon, and the space behind it. The words always say the same, so that it can be left out.
    private(set) var isIcon = false

    init(_ text: String, _ tone: Tone, _ cut: Cut? = nil, link: Link? = nil) {
        self.text = text
        self.tone = tone
        self.cut = cut
        self.link = link
    }

    static func icon(_ emoji: String, _ tone: Tone = .primary, link: Link? = nil) -> Run {
        var run = Run(emoji + " ", tone, link: link)
        run.isIcon = true
        return run
    }
}

struct Line: Equatable {
    var runs: [Run] = []

    var width: Int {
        runs.reduce(0) { $0 + TextWidth.of($1.text) }
    }

    /// The line cut at its end. Only a terminal too narrow for a name and a number comes to this.
    func clipped(to columns: Int) -> Line {
        var left = columns
        var line = Line()
        for var run in runs where left > 0 {
            run.text = run.text.clipped(to: left)
            left -= TextWidth.of(run.text)
            line.runs.append(run)
        }
        return line
    }
}
