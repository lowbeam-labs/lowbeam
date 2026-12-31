import Foundation

// MARK: - What is worth building next, and what from the world of AI would help

extension StatusLayout {
    func idea(columns: Int) -> LineLayout {
        guard let nextStep else { return LineLayout() }
        let (text, tone): (String, Tone) =
            switch nextStep {
            case .suggestion(let sentence): (sentence, .primary)
            case .awaited: ("finding an idea…", .quiet)
            case .open: ("tell Claude what you want to build, and an idea follows", .quiet)
            case .postponed: ("an idea follows in a few minutes", .quiet)
            case .failed: ("the last try failed, another one follows", .quiet)
            }
        return Self.sentence(after: .label("💡", SuggestionRequest.label), Run(text, tone), columns: columns)
    }

    /// What in the choices of the user nobody can make sense of.
    func mistake(columns: Int) -> LineLayout {
        guard let mistake else { return LineLayout() }
        return Self.sentence(
            after: .label("🔧", "Your choices"), Run(mistake, .state(.warning)), detail: ", and /lowbeam helps",
            columns: columns)
    }

    /// A label and a sentence that is cut after a whole word where there is no room for more. A detail behind it goes
    /// first.
    private static func sentence(
        after label: Segment, _ text: Run, detail: String = "", columns: Int
    ) -> LineLayout {
        let room = columns - label.width(nameLimit: .max, isFirst: true)
        let hasRoom = !detail.isEmpty && TextWidth.of(text.text) + TextWidth.of(detail) <= room
        var sentence = text
        sentence.cut = .sentence
        return LineLayout(left: [label, Segment([sentence])] + (hasRoom ? [Segment([Run(detail, .quiet)])] : []))
    }
}

extension StatusLayout {
    func find(columns: Int) -> LineLayout {
        guard let upgrade else { return LineLayout() }
        let (sentence, detail): (Run, String) =
            switch upgrade {
            case .find(let find):
                (
                    Run(find.text, .primary, link: find.item.link.flatMap { Link($0) }),
                    merit(of: find.item).map { " (\($0))" } ?? ""
                )
            case .awaited: (Run("finding an upgrade…", .quiet), "")
            case .postponed: (Run("an upgrade follows in a few minutes", .quiet), "")
            case .failed: (Run("the last try failed, another one follows", .quiet), "")
            }
        return Self.sentence(
            after: .label("🚀", UpgradeRequest.label), sentence, detail: detail, columns: columns)
    }

    /// Why it is worth a look: it is new, or many people use it.
    private func merit(of item: RadarItem) -> String? {
        if let date = item.date, let novelty = novelty(since: date) { return novelty }
        return item.installs.flatMap { $0 < 1000 ? nil : "\(Reading.count($0)) installs" }
    }

    private func novelty(since date: Date) -> String? {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: now))
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
        return switch days {
        case ..<1: "new today"
        case 1: "new yesterday"
        case 2..<7: "new this week"
        case 7..<30: "new since \(Reading.date(date, calendar: calendar))"
        default: nil
        }
    }
}
