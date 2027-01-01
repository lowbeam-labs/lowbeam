import Foundation

/// Puts this program and what belongs to it in their places, and takes them away again.
package struct Installer {
    package enum Option: String {
        /// Claude also says what a session is about, what is worth building next, and what is new that would help most.
        case ideas = "--with-ideas"
        /// It does not.
        case noIdeas = "--without-ideas"
        /// Every new session starts at the highest effort.
        case highestEffort = "--highest-effort"
    }

    package enum Failure: Error, Equatable, CustomStringConvertible {
        case isForEverybody
        case isNoPath(String)
        case noClaudeCode
        case oldClaudeCode(String)
        case isMissing(URL)
        case isUnreadable(URL)
        case isProtected(URL)
        case isInTheWay(URL)
        case hasChanged(URL)
        case leadsNowhere(URL, to: URL)
        case doesNotStart
        case isBusy

        package var description: String {
            switch self {
            case .isForEverybody: "This is for your own account, and not for the whole Mac. Run it again without sudo."
            case .isNoPath(let folder):
                "CLAUDE_CONFIG_DIR has to be the whole path of a folder, and here it is \(folder). The shell makes one of "
                    + "~/.claude-work, for example, but not when that is in quotation marks."
            case .noClaudeCode:
                "There is no Claude Code here, or not in your PATH: https://code.claude.com/docs/en/setup"
            case .oldClaudeCode(let version):
                "This needs Claude Code \(Installer.oldestClaudeCode) or later, and here is \(version). "
                    + "`claude update` gets the newest one, or `brew upgrade claude-code` if it came with Homebrew."
            case .isMissing(let file): "\(file.path) is missing. Get the whole package once more."
            case .isUnreadable(let file):
                "\(file.path) was left alone, because Claude Code could not read it either: it is not valid JSON, or its "
                    + "hooks are in another form. Often a comma or a quotation mark is missing, or there is one too many."
            case .isProtected(let file):
                "\(file.path) cannot be changed, so nothing was installed or removed. Maybe another program makes that file."
            case .isInTheWay(let file):
                "\(file.path) has the name of a part of Lowbeam and is something else, so nothing was installed. Move it "
                    + "or give it another name, and run this again."
            case .hasChanged(let file): "\(file.path) has changed in the meantime and was left alone. Run this again."
            case .leadsNowhere(let file, let place):
                "\(file.path) is a link to \(place.path), and the folder of that is not there at the moment, so nothing "
                    + "was changed. Run this again when it is there."
            case .doesNotStart: "The program does not start on this Mac."
            case .isBusy:
                "Lowbeam is being installed or removed in another window. Answer what it asks there, and run this again."
            }
        }
    }

    /// Older ones ignore all settings when they do not know one of the hooks, or count the context in another way.
    static let oldestClaudeCode = "2.1.336"
    private static let skills = ["lowbeam", "build-next", "ai-upgrade"]
    /// For so many milliseconds it waits for another installer.
    private static let patience = 60_000
    private static let startLine = "[[ -r ~/.claude/bin/claude.zsh ]] && source ~/.claude/bin/claude.zsh"
    private static let startNote = """

        # Claude Code starts at its highest effort: https://code.claude.com/docs/en/model-config#adjust-effort-level
        \(startLine)

        """

    /// A file of the user as it is going to be.
    private struct Change {
        var file: UserFile
        var content: Data
        /// What is said to the user, before the name of the file and behind it.
        var words: (before: String, behind: String)
    }

    /// Whether the administrator of the Mac runs this. All files would be theirs, and Claude Code could not change its
    /// own settings any longer.
    var isAdministrator = false
    /// This program, wherever it is now.
    var program: URL
    /// Where it belongs, with the start command.
    var bin: URL
    /// Where Claude Code has its settings and skills.
    var claudeFolder: URL
    var company: CompanySettings
    var shellFile: URL
    var data: URL
    var caches: URL
    /// What `claude --version` prints. Nil when there is none.
    var claudeVersion: () -> String?
    /// Whether a program starts here.
    var starts: (URL) -> Bool
    /// Asks the user a question that can be answered with yes or no. Nil when nobody is there.
    var ask: (String) -> Bool?
    var now: Date
    var say: (String) -> Void

    /// What to tell the user about an error of this program, or of macOS.
    package static func words(for error: any Error) -> String {
        switch error {
        case is Failure, is Configuration.Failure, is ChoiceEditor.Failure: "\(error)"
        default: error.localizedDescription
        }
    }

    // MARK: Installing

    /// `package` is the folder with everything that belongs to the program. Before anything changes, it is clear that
    /// everything can.
    package func install(from package: URL, with options: Set<Option> = []) throws {
        guard !isAdministrator else { throw Failure.isForEverybody }
        guard let version = claudeVersion()?.split(separator: " ").first.map(String.init) else {
            throw Failure.noClaudeCode
        }
        guard Version.isAtLeast(Self.oldestClaudeCode, version) else { throw Failure.oldClaudeCode(version) }
        try takingTurns { try place(from: package, with: options) }
    }

    /// Somebody can have pasted the line in two windows. Then the second one comes to the same end, only a little
    /// later.
    private func takingTurns(_ body: () throws -> Void) throws {
        let folder = data.deletingLastPathComponent()
        guard try FolderLock.holding(folder, attempts: Self.patience, body) != nil else { throw Failure.isBusy }
    }

    private func place(from package: URL, with options: Set<Option>) throws {
        let part = { (path: String) in
            let file = package.appending(path: path)
            guard let content = try Data(contentsIfPresent: file) else { throw Failure.isMissing(file) }
            return content
        }
        var parts = try Self.skills.map { (file: file(ofSkill: $0), content: try part("skills/\($0)/SKILL.md")) }

        let settings = try UserFile(settingsFile)
        guard let old = JSONText(settings.content ?? Data()), let new = OwnSettings.added(to: old) else {
            throw Failure.isUnreadable(settings.file)
        }
        var changes: [Change] = []
        // Whoever has the start command already gets the new one, and nobody else gets one unasked.
        let shell = try UserFile(shellFile)
        let text = shell.content ?? Data()
        let hasStartLine = text.split(separator: 0x0A).contains { $0.elementsEqual(Self.startLine.utf8) }
        if hasStartLine || options.contains(.highestEffort) { parts.append((startCommand, try part("claude.zsh"))) }
        if !hasStartLine, options.contains(.highestEffort) {
            changes.append(
                Change(
                    file: shell, content: text + Data(Self.startNote.utf8),
                    words: ("Added to", "the start command, which counts in every new window with zsh")))
        }
        // The program is the same for all folders with settings, so its commands are as new everywhere.
        for folder in otherFolders {
            for skill in Self.skills where isThereAndOurs(file(ofSkill: skill, in: folder)) {
                parts.append((file(ofSkill: skill, in: folder), try part("skills/\(skill)/SKILL.md")))
            }
        }
        // They come last, because with them it begins.
        changes.append(Change(file: settings, content: new.data, words: ("Added to", "the status line and its hooks")))
        let ideas = try UserFile(configurationFile)
        for change in changes { try change.file.checkPermission(for: change.content) }
        for file in [place] + parts.map(\.file) where try Data(contentsIfPresent: file).map(isOurs) == false {
            throw Failure.isInTheWay(file)
        }
        for file in [place] + parts.map(\.file) where !UserFile.canBeReplaced(file) { throw Failure.isProtected(file) }
        // Nobody is asked before it is clear that it works.
        let choices = try choices(in: ideas, options)
        if let choices { try ideas.checkPermission(for: choices.data) }

        try Cancellation.held(placeProgram)
        if let choices, choices.data != ideas.content ?? JSONText.empty.data {
            try ideas.change(to: choices.data, backup: nil)
        }
        for part in parts { try place(part.content, at: part.file) }
        let isNew = !OwnSettings.hasOurStatusLine(old)
        let former = isNew ? old.text(at: ["statusLine"]).flatMap { $0 == "null" ? nil : $0 } : nil
        // This also says that it is installed here, for whoever removes it somewhere else.
        if isNew || !FileManager.default.fileExists(atPath: formerStatusLine.path) {
            try place(Data((former ?? "null").utf8), at: formerStatusLine)
        }
        // Nothing is said before all of it is done. Then every word is true, and whoever reads only the first line,
        // with which this program ends, has everything all the same.
        let changed = try changes.compactMap(apply)
        if let obstacle = obstacle(in: old) {
            say("Lowbeam \(Version.current) is installed, but Claude Code does not show it.")
            say(obstacle)
        } else {
            say(
                "Lowbeam \(Version.current) is installed. Claude Code shows it below the input field within seconds, also "
                    + "in the sessions that are open.")
        }
        changed.forEach(say)
        if former != nil { say("The status line that you had before comes back when you remove this one.") }
        let hasSkills = !company.bansSkills
        sayWhatClaudeSays(by: choices, hasSkills: hasSkills)
        say(
            hasSkills
                ? "To change what you see, type /lowbeam in Claude Code and say how you want it."
                : "To change what you see, run \(short(place)) --choices, which says how. There is no /lowbeam here, "
                    + "because your company has set \"\(CompanySettings.pluginsOnly)\" for Claude Code.")
        say("To remove it: \(removal(from: claudeFolder))")
    }

    /// Why Claude Code does not show it, and who can change that.
    private func obstacle(in settings: JSONText) -> String? {
        guard let ban = company.ban else {
            return settings.content["disableAllHooks"] as? Bool == true
                ? "Your settings have \"disableAllHooks\", and with that Claude Code shows no status line. Take it out of "
                    + "\(short(settingsFile)) to see this one." : nil
        }
        let reason =
            switch ban {
            case .onlyTheirs: "has set \"\(ban.rawValue)\", which allows no status line but one of the company."
            case .off: "has set \"\(ban.rawValue)\", which turns off every status line."
            case .theirs: "has a status line of its own, and Claude Code shows only that one."
            }
        return "Your company \(reason) Only an administrator of your company can change that."
    }

    private func sayWhatClaudeSays(by choices: JSONText?, hasSkills: Bool) {
        guard let choices else { return say(Configuration.Failure.isDamaged.description) }
        let configuration = Configuration(json: choices.data)
        let models = [configuration.topicModel, configuration.suggestionModel, configuration.upgradeModel]
        let words = ["what a session is about", "what to build next", "which news would help"]
        let on = zip(words, models).filter { $1 != nil }.map(\.0)
        let list = (on.isEmpty ? words : on).formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
        let way = { (change: String) in
            hasSkills ? "type /lowbeam turn \(change) the ideas" : "see \(short(place)) --choices"
        }
        say(
            on.isEmpty
                ? "Claude can also say \(list). That costs some cents an hour, and more in a new project. To start it, "
                    + way("on") : "Claude says \(list). To stop that, " + way("off"))
    }

    /// The new one has to work before it takes the place of the old one. macOS checks a program when it starts for the
    /// first time, which is over with that, too.
    private func placeProgram() throws {
        guard place.resolvingSymlinksInPath() != program.resolvingSymlinksInPath() else { return }
        let draft = bin.appending(path: ".lowbeam.new")
        defer { try? FileManager.default.removeItem(at: draft) }
        // Its content alone, without the mark of a download.
        try self.place(try Data(contentsOf: program), at: draft)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: draft.path)
        guard starts(draft) else { throw Failure.doesNotStart }
        guard rename(draft.path, place.path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: place.path])
        }
    }

    /// A file that is there whole at any time, for a session that needs it in this moment.
    private func place(_ content: Data, at file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.writeWhole(to: file)
    }

    /// What asks Claude, and with which model.
    private static let ideas = zip(Choice.ideas, ["haiku", "sonnet", "sonnet"]).map { (choice: $0, model: $1) }
    private static let question = """
        Claude can also say in the status line what a session is about, what to build next and which AI news would help.
        That costs some cents an hour, and 20 to 40 cents when you open a project for the first time. All of it counts
        toward your plan or your bill. You can stop it at any time.
        Turn it on?
        """

    private var configurationFile: URL { data.appending(path: "config.json") }

    /// The choices of the user with the ideas of Claude in them. Those that somebody has chosen already stay as they
    /// are, unless all of them have to go. When nobody is there to ask, nothing begins that costs something. Nil when
    /// nobody can read them and nothing has to change there: that is no reason not to get a newer version.
    private func choices(in file: UserFile, _ options: Set<Option>) throws -> JSONText? {
        guard var choices = JSONText(file.content ?? Data()) else {
            if options.isDisjoint(with: [.ideas, .noIdeas]) { return nil }
            throw Configuration.Failure.isDamaged
        }
        let known = Set(choices.content.keys.compactMap(Choice.named))
        var open = Self.ideas.filter { !known.contains($0.choice) }
        let answer: Bool?
        if options.contains(.noIdeas) {
            (answer, open) = (false, Self.ideas)
        } else if options.contains(.ideas) {
            answer = true
        } else {
            answer = open.count == Self.ideas.count ? ask(Self.question) : nil
        }
        guard let answer else { return choices }
        for (choice, model) in open { choices.set(choice.rawValue, to: "\"\(answer ? model : "off")\"") }
        return choices
    }

    // MARK: Removing

    /// Takes it out of one folder with settings, and with the last one goes everything else. What it has kept stays,
    /// because nobody could get that back.
    package func uninstall() throws { try takingTurns(remove) }

    private func remove() throws {
        var changes: [Change] = []
        let settings = try UserFile(settingsFile)
        if let content = settings.content {
            let former = try Data(contentsIfPresent: formerStatusLine).map { String(decoding: $0, as: UTF8.self) }
                .flatMap { $0 == "null" ? nil : $0 }
            guard let old = JSONText(content), let new = OwnSettings.removed(from: old, former: former) else {
                throw Failure.isUnreadable(settings.file)
            }
            changes.append(
                Change(file: settings, content: new.data, words: ("Taken out of", "the status line and its hooks")))
        }
        let shell = try UserFile(shellFile)
        let others = otherFolders
        if let content = shell.content, others.isEmpty {
            // Byte by byte, because nobody knows how the rest of it is written.
            let lines = Array(content).replacing(Array(Self.startNote.utf8), with: [])
                .split(separator: 0x0A, omittingEmptySubsequences: false).filter {
                    !$0.elementsEqual(Self.startLine.utf8)
                }
            changes.append(
                Change(
                    file: shell, content: Data(lines.joined(separator: [0x0A])),
                    words: ("Taken out of", "the start command")))
        }
        for change in changes { try change.file.checkPermission(for: change.content) }
        let skills = Self.skills.filter { isThereAndOurs(file(ofSkill: $0)) }
        let programs = others.isEmpty ? [startCommand, place].filter(isThereAndOurs) : []
        for file in skills.map({ file(ofSkill: $0) }) + programs where !UserFile.canBeReplaced(file) {
            throw Failure.isProtected(file)
        }

        let changed = try changes.compactMap(apply)
        for skill in skills { remove(file(ofSkill: skill), below: claudeFolder) }
        remove(formerStatusLine, below: data)
        let names = skills.map { "/" + $0 }
        guard others.isEmpty else {
            changed.forEach(say)
            if !names.isEmpty { say("Removed: \(names.joined(separator: ", ")).") }
            say("The program stays, because the settings in \(others.map(short).joined(separator: " and ")) need it.")
            for folder in others { say("To remove it there, too: \(removal(from: folder))") }
            return
        }
        for program in programs { remove(program, below: bin.deletingLastPathComponent()) }
        try? FileManager.default.removeItem(at: caches)
        changed.forEach(say)
        let removed = (programs.contains(place) ? [short(place)] : []) + names
        if !removed.isEmpty {
            say("Removed: \(removed.joined(separator: ", ")).")
        } else if changed.isEmpty {
            say("Lowbeam is not installed here.")
        }
        guard FileManager.default.fileExists(atPath: data.path) else { return }
        say("Your data is still in \(short(data)). Delete that folder, too, if you do not come back.")
    }

    /// The other folders with settings that have the status line as well: the usual one, and those that somebody has
    /// chosen with `CLAUDE_CONFIG_DIR`. One can be a link to another.
    private var otherFolders: [URL] {
        let notes = FileManager.default.enumerator(atPath: formerStatusLines.path)?.compactMap { $0 as? String } ?? []
        let chosen = notes.filter { $0.hasSuffix("/statusLine.json") }.sorted()
            .map { URL(filePath: "/" + $0).deletingLastPathComponent() }
        var seen: Set = [claudeFolder.resolvingSymlinksInPath().path]
        return ([usualFolder] + chosen).filter { folder in
            guard seen.insert(folder.resolvingSymlinksInPath().path).inserted else { return false }
            let settings = try? Data(contentsOf: folder.appending(path: "settings.json"))
            return settings.flatMap { JSONText($0) }.map(OwnSettings.hasOurStatusLine) == true
        }
    }

    /// What to type to take it out of a folder with settings.
    private func removal(from folder: URL) -> String {
        let command = "\(short(place)) --uninstall"
        if folder.resolvingSymlinksInPath().path != usualFolder.resolvingSymlinksInPath().path {
            return "CLAUDE_CONFIG_DIR='\(folder.path)' \(command)"
        }
        // The variable can be set where somebody types this.
        return folder.path == claudeFolder.path ? command : "CLAUDE_CONFIG_DIR= \(command)"
    }

    /// Whether this is the program, or came with it. All of that names the program, and nothing else that has the same
    /// name as one of them.
    private func isOurs(_ content: Data) -> Bool { content.range(of: Data(OwnSettings.program.utf8)) != nil }

    private func isThereAndOurs(_ file: URL) -> Bool { (try? Data(contentsOf: file)).map(isOurs) == true }

    /// With the folders that it was in, as long as nothing else is in them, up to one that stays.
    private func remove(_ file: URL, below folder: URL) {
        try? FileManager.default.removeItem(at: file)
        var parent = file.deletingLastPathComponent()
        while parent.path.hasPrefix(folder.path + "/"), rmdir(parent.path) == 0 { parent.deleteLastPathComponent() }
    }

    // MARK: Places

    private var place: URL { bin.appending(path: "lowbeam") }

    private var settingsFile: URL { claudeFolder.appending(path: "settings.json") }

    private var startCommand: URL { bin.appending(path: "claude.zsh") }

    private var usualFolder: URL { bin.deletingLastPathComponent() }

    private func file(ofSkill name: String, in folder: URL? = nil) -> URL {
        (folder ?? claudeFolder).appending(path: "skills/\(name)/SKILL.md")
    }

    /// The text of the status line that was in these settings before, or null. It is the same whichever way somebody
    /// names their folder.
    private var formerStatusLine: URL {
        formerStatusLines.appending(path: claudeFolder.resolvingSymlinksInPath().path + "/statusLine.json")
    }

    private var formerStatusLines: URL { data.appending(path: "former") }

    /// What there is to say about it, or nil when it was like that already.
    private func apply(_ change: Change) throws -> String? {
        guard change.content != change.file.content else { return nil }
        let backup = Backups(folder: data.appending(path: "backups"), now: now).place(for: change.file.file)
        try change.file.change(to: change.content, backup: backup)
        let former = change.file.content == nil ? "" : " As it was before, it is in \(short(backup))."
        return "\(change.words.before) \(short(change.file.file)): \(change.words.behind).\(former)"
    }

    /// A path as people write it.
    private func short(_ file: URL) -> String {
        let home = bin.deletingLastPathComponent().deletingLastPathComponent()
        for path in [home.path, home.resolvingSymlinksInPath().path] where file.path.hasPrefix(path + "/") {
            return "~" + file.path.dropFirst(path.count)
        }
        return file.path
    }
}
