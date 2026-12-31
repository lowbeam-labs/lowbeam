import Foundation

/// Looks for the one thing from the world of AI that would help most in a codebase. Claude chooses it from lists of
/// what there is, and nothing is shown that is not in them.
package struct UpgradeScout {
    package enum Failure: String, Error, CustomStringConvertible {
        case alreadyLooking = "Somebody is looking for an AI upgrade right now."
        case noLists = "The lists of what is new cannot be had. Is this Mac online?"
        case noAnswer = "Claude Code gave no answer. To see why, run: claude --print hello"
        case noFind = "Nothing was found that is in the lists and not in use here."
        case tooSoon = "The last look failed a short while ago. The next one follows by itself."
        case noPlace =
            "The folder for upgrades cannot be used: ~/Library/Application Support/lowbeam"

        package var description: String { rawValue }
    }

    /// Why an answer is no good, in words that are passed on.
    struct Objection: Error {
        var text: String
    }

    static let timeout: Duration = .seconds(300)
    /// What a look can cost, in US dollars, with everything that has to be asked again.
    static let budget = 0.5
    /// With less than this, nobody gets anywhere.
    private static let leastBudget = 0.1

    /// Nil where there is no code: then it is about the setup in general.
    var codebase: Codebase?
    var log: UpgradeLog
    var settled: SettledUpgrades
    var radar: Radar
    /// Only looked up when somebody looks, because it takes a moment.
    var setup: () -> ClaudeSetup
    var rules: [String]
    /// What was said in the session last, the newest at the end.
    var messages: [String]
    var model: String
    /// Runs Claude Code with a text as its standard input, in a directory.
    var run: (_ run: BackgroundRun, _ input: String, _ directory: String) -> CommandResult
    var recordCost: (Double) -> Void
    var now: () -> Date = Date.init

    /// The find that stands from now on. Unless somebody asks for it by hand, nobody looks before it is time, and
    /// nobody pays for a look when nothing is new. Only one looks at a time.
    package func look(byHand: Bool) throws -> String {
        let find: UpgradeLog.Find?
        do {
            find = try FolderLock.holding(log.folder, attempts: 100) {
                guard byHand || log.isDue(now: now()) else {
                    guard let current = log.current(at: now()) else { throw Failure.tooSoon }
                    return current
                }
                try log.begin(at: now())
                return try search()
            }
        } catch let error where !(error is Failure) {
            throw Failure.noPlace
        }
        guard let find else { throw Failure.alreadyLooking }
        return find.text
    }

    private func search() throws -> UpgradeLog.Find {
        let items = (try? radar.items(now: now())) ?? []
        guard !items.isEmpty else { throw Failure.noLists }
        let ids = Set(items.map(\.id))
        let setup = setup()
        let settled = settled.entries
        let current = log.current(at: now()).flatMap { find in
            Self.isKnown(find.item, setup) || settled.contains { $0.id == find.item.id } ? nil : find
        }
        if let current, ids.isSubset(of: log.seen) {
            try log.end(at: now(), seen: ids)
            return current
        }

        var request = UpgradeRequest(
            hasCodebase: codebase != nil, lists: radar.lists, setup: setup, rules: rules, messages: messages,
            current: current,
            former: log.finds.filter { $0 != current }.map(\.text)
                + settled.filter { entry in !log.finds.contains { $0.item.id == entry.id } }.map(\.text))
        var spent = 0.0
        var wasPaid = false
        do {
            for _ in 1...2 where Self.budget - spent >= Self.leastBudget {
                let result = ask(request, budget: Self.budget - spent)
                // A run that is stopped does not say what it has cost.
                wasPaid = wasPaid || result == .timedOut
                guard case .finished(_, let output) = result, let answer = BackgroundAnswer(json: Data(output)) else {
                    throw Failure.noAnswer
                }
                if let cost = answer.cost, cost > 0 {
                    recordCost(cost)
                    spent += cost
                    wasPaid = true
                }
                guard let texts = answer.texts else { throw Failure.noAnswer }
                switch check(texts, items, setup, settled, current: current) {
                case .success(let find):
                    try log.end(at: now(), with: find == current ? nil : find, seen: ids)
                    return find
                case .failure(let objection): request.complaint = objection.text
                }
            }
            throw Failure.noFind
        } catch {
            if wasPaid { try log.markPaid() }
            throw error
        }
    }

    private func ask(_ request: UpgradeRequest, budget: Double) -> CommandResult {
        run(
            UpgradeRequest.run(model: model, budget: budget, lists: radar.lists), request.prompt,
            codebase?.root ?? radar.lists.path)
    }

    /// Claude can be wrong about what exists. This cannot: it looks the thing up.
    private func check(
        _ answer: JSONObject, _ items: [RadarItem], _ setup: ClaudeSetup, _ settled: [SettledUpgrades.Entry],
        current: UpgradeLog.Find?
    ) -> Result<UpgradeLog.Find, Objection> {
        // One line, without the marks of Markdown that some models put around names.
        let text = { (key: String) in
            (answer.text(key) ?? "").replacing("`", with: "").split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
        }
        let id = text("id").lowercased()
        // To name what is shown is to keep it, too.
        if id == UpgradeRequest.keep || id == current?.item.id {
            return current.map { .success($0) } ?? .failure(Objection(text: "There is nothing shown that could stay."))
        }
        guard let item = items.first(where: { $0.id == id }) else {
            return .failure(Objection(text: "No line has the ID \"\(id)\"."))
        }
        let (name, sentence) = (item.kind == .plugin ? item.name ?? "" : text("name"), text("suggestion"))
        if log.finds.contains(where: { $0.item.id == item.id }) || settled.contains(where: { $0.id == item.id }) {
            return .failure(Objection(text: "The thing on line \(id) was shown before."))
        }
        if Self.isKnown(item, setup) {
            return .failure(Objection(text: "The plugin \(name) is in use here already, or was turned off."))
        }
        guard Self.mentions(item.text, name) else {
            return .failure(Objection(text: "The line \(id) says nothing about \"\(name)\"."))
        }
        guard Self.mentions(sentence, name) else {
            return .failure(Objection(text: "The suggestion has to begin with the name \"\(name)\"."))
        }
        guard sentence.count <= UpgradeRequest.length * 3 / 2 else {
            return .failure(Objection(text: "The suggestion is too long: \(sentence.count) characters."))
        }
        guard !sentence.hasMoreThanWords else {
            return .failure(Objection(text: "The suggestion has to be plain words, without addresses and commands."))
        }
        let why = String(text("why").prefix(300))
        return .success(
            .init(text: sentence, name: name, why: why.hasMoreThanWords ? "" : why, item: item, at: now()))
    }

    /// Whether it is a plugin that the user has already, turned on or off.
    private static func isKnown(_ item: RadarItem, _ setup: ClaudeSetup) -> Bool {
        item.kind == .plugin && item.name.map((setup.plugins + setup.pluginsTurnedOff).contains) == true
    }

    /// Whether a text has every word of a name, also in the plural.
    static func mentions(_ text: String, _ name: String) -> Bool {
        let words = { (text: String) in text.lowercased().split { !$0.isLetter && !$0.isNumber } }
        let known = words(text)
        let wanted = words(name)
        return !wanted.isEmpty && wanted.allSatisfy { word in known.contains { $0.hasPrefix(word) } }
    }
}
