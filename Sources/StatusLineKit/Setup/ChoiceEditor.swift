import Foundation

/// Changes config.json for whoever says in a command what they want, and never to something that makes no sense.
package struct ChoiceEditor {
    package enum Failure: Error, Equatable, CustomStringConvertible {
        case noSuchChoice(String)
        /// What is wrong, and what it can be.
        case makesNoSense(mistake: String, meaning: String)

        package var description: String {
            switch self {
            case .noSuchChoice(let name):
                "There is no choice \"\(name)\". There are: " + Choice.allCases.map(\.rawValue).joined(separator: ", ")
            case .makesNoSense(let mistake, let meaning): "Nothing was changed: \(mistake). It is \(meaning)."
            }
        }
    }

    var file: URL
    var backups: Backups

    /// What can be chosen, and how it is now, or what is wrong with the file. It never fails: `/lowbeam` begins with
    /// it, and Claude Code gives a skill up when such a command does.
    package func overview() -> String {
        let text: JSONText
        do {
            text = try read(UserFile(file))
        } catch {
            return """
                \(Installer.words(for: error))
                When it is right again, everything in it counts. \(OwnSettings.program) --reset makes everything look as \
                usual instead, and keeps a copy of the file as it is.

                """
        }
        let column = 13
        let rows = Choice.allCases.map { choice in
            let own = key(of: choice, in: text).flatMap { text.text(at: [.key($0)]) }
            let name = choice.rawValue.padding(toLength: column, withPad: " ", startingAt: 0)
            return """
                \(name)\(choice.meaning)
                \(String(repeating: " ", count: column))now: \(own ?? "as usual, " + choice.usual)
                """
        }
        let mistakes = Configuration(json: text.data).mistakes.map { "\nThis makes no sense: \($0)." }
        return """
            These choices are in ~/Library/Application Support/lowbeam/config.json. A change counts at once.

            \(rows.joined(separator: "\n"))
            \(mistakes.joined())
            \(OwnSettings.program) --set NAME VALUE changes one of them, and --reset NAME makes it as usual again.
            """
    }

    /// `value` is JSON, or a text without quotation marks.
    package func set(_ name: String, to value: String) throws -> String {
        let choice = try choice(name)
        // Foundation also takes what Claude Code and this program refuse, such as a comma behind the last item.
        let isJSON =
            (try? JSONSerialization.jsonObject(with: Data(value.utf8), options: .fragmentsAllowed)) != nil
            && JSONText(Data("{\"value\": \(value)}".utf8)) != nil
        let new = try isJSON ? value : String(decoding: JSONEncoder().encode(value), as: UTF8.self)
        var alone = JSONText.empty
        alone.set(choice.rawValue, to: new)
        if let mistake = Configuration(json: alone.data).mistakes.first {
            throw Failure.makesNoSense(mistake: mistake, meaning: choice.meaning)
        }
        let file = try UserFile(file)
        var text = try read(file)
        text.set(key(of: choice, in: text) ?? choice.rawValue, to: new)
        try file.checkPermission(for: text.data)
        try file.change(to: text.data, backup: nil)
        return "\(choice) is \(new) now."
    }

    /// Makes these as usual again, or everything that somebody can see when none is named.
    package func reset(_ names: [String]) throws -> String {
        guard !names.isEmpty else { return try resetAll() }
        let choices = try names.map(choice)
        let file = try UserFile(file)
        var text = try read(file)
        for choice in choices {
            while let key = key(of: choice, in: text) { text.remove(at: [.key(key)]) }
        }
        try file.checkPermission(for: text.data)
        if file.content != nil { try file.change(to: text.data, backup: nil) }
        return choices.map { "\($0) is as usual: \($0.usual)." }.joined(separator: "\n")
    }

    /// What Claude says stays on, because the user has said yes to it, and to what it costs. Whatever else is in the
    /// file goes, also what nobody can read.
    private func resetAll() throws -> String {
        let file = try UserFile(file)
        let old = try? read(file)
        var new = JSONText.empty
        for choice in Choice.ideas {
            guard let old, let key = key(of: choice, in: old), old.content[key] is String,
                let value = old.text(at: [.key(key)])
            else { continue }
            new.set(choice.rawValue, to: value)
        }
        try file.checkPermission(for: new.data)
        var words = ["Everything looks as usual again."]
        if let content = file.content, content != new.data {
            let backup = backups.place(for: file.file)
            try file.change(to: new.data, backup: backup)
            words[0] += " The file as it was before is \(backup.path)."
        }
        let choices = Configuration(json: new.data)
        let isOn = [choices.topicModel, choices.suggestionModel, choices.upgradeModel].contains { $0 != nil }
        if old == nil {
            words.append(
                "Nobody could read whether Claude was to say something, so it does not: /lowbeam turn on the ideas")
        } else if isOn {
            words.append("What Claude says stays as it is: topics, suggestions and upgrades.")
        }
        return words.joined(separator: "\n")
    }

    private func choice(_ name: String) throws -> Choice {
        guard let choice = Choice.named(name) else { throw Failure.noSuchChoice(name) }
        return choice
    }

    private func read(_ file: UserFile) throws -> JSONText {
        guard let text = JSONText(file.content ?? Data()) else { throw Configuration.Failure.isDamaged }
        return text
    }

    /// The name that the file has for it, which can be written in another way.
    private func key(of choice: Choice, in text: JSONText) -> String? {
        text.content.keys.sorted().first { Choice.named($0) == choice }
    }
}

extension JSONText {
    /// A file with nothing in it yet.
    static let empty = JSONText(Data("{}\n".utf8))!
}
