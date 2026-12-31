/// The lines there are, in their usual order. The user knows them by these names.
enum LineName: String, CaseIterable {
    case project
    case pullRequest = "pull request"
    case work
    case arrival = "done by"
    case context
    case limits
    case cost
    case sessions = "all sessions"
    case skills = "skills used"
    case suggestion = "build next"
    case upgrade = "ai upgrade"

    /// Those that say the least about the session leave a low window first, then the ideas, and then what Claude Code
    /// itself shows. The others always stay.
    static let leaving: [LineName] = [
        .skills, .sessions, .pullRequest, .upgrade, .suggestion, .work, .arrival, .cost,
    ]

    /// However somebody writes it: "Done by", "doneBy" and "done" are the same, as long as only one can be meant.
    init?(_ text: String) {
        let text = text.lettersOnly
        let names = Self.allCases.filter { $0.rawValue.lettersOnly.contains(text) }
        guard text.count > 2, names.count == 1, let name = names.first else { return nil }
        self = name
    }
}

/// Which lines there are, and what they are made of.
struct Arrangement: Equatable {
    /// From top to bottom. Nil for all of them in their usual order.
    var lines: [LineName]?
    var hasRightSide = true
    var hasIcons = true
    /// How many lines there are at most. Nil when that depends on the window.
    var height: Int?

    /// Whether the user wants to see one of them. Nobody pays for what is on none.
    func shows(_ names: LineName...) -> Bool { lines.map { !Set(names).isDisjoint(with: $0) } ?? true }

    /// A line with nothing in it that the user does not want.
    func applied(to layout: LineLayout) -> LineLayout {
        var layout = hasIcons ? layout : layout.withoutIcons
        if !hasRightSide { layout.right = [] }
        return layout
    }
}

extension String {
    /// What is the same in however many ways to write a name.
    var lettersOnly: String { lowercased().filter(\.isLetter) }
}

extension CaseIterable where Self: RawRepresentable<String> {
    /// The one with this name, however somebody writes it, such as "right side".
    static func named(_ text: String) -> Self? { allCases.first { $0.rawValue.lettersOnly == text.lettersOnly } }
}
