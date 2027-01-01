import Foundation
import Testing

@testable import StatusLineKit

final class InstallerTests {
    private let folder: TemporaryFolder
    private var said: [String] = []
    /// What was there when it said the first word.
    private var filesAtFirst: [String]?
    /// What somebody else does while it is at work.
    private var meanwhile: () throws -> Void = {}
    /// What has started, and with which permissions.
    private var started: [String] = []
    private var version: String? = "2.1.356 (Claude Code)\n"
    private var doesStart = true
    /// What the user says when asked, and how often that was.
    private var answer: Bool?
    private var questions = 0

    private static let program = "the program, which is \(OwnSettings.program)"

    init() throws {
        folder = try TemporaryFolder()
        try folder.write(Self.program, to: "download/lowbeam")
        try folder.write("change it: \(OwnSettings.program) --set", to: "package/skills/lowbeam/SKILL.md")
        try folder.write(Self.planIt, to: "package/skills/build-next/SKILL.md")
        try folder.write("set it up: \(OwnSettings.program) --upgrade", to: "package/skills/ai-upgrade/SKILL.md")
        try folder.write(Self.claude, to: "package/claude.zsh")
    }

    private func url(_ path: String) -> URL { folder.url.appending(path: path) }

    private func text(_ path: String) -> String? {
        (try? Data(contentsOf: url(path))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Every file in the home folder.
    private func files() -> [String] {
        let all = FileManager.default.enumerator(atPath: url("home").path)?.compactMap { $0 as? String } ?? []
        return all.filter { path in
            // Where it notes in which folders it is installed.
            guard !path.hasPrefix("data/former/") else { return false }
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: url("home/" + path).path, isDirectory: &isFolder)
                && !isFolder.boolValue
        }.sorted()
    }

    private func installer(claudeFolder: String = "home/.claude") -> Installer {
        Installer(
            program: url("download/lowbeam"), bin: url("home/.claude/bin"), claudeFolder: url(claudeFolder),
            company: CompanySettings(
                claudeFolder: url(claudeFolder), profiles: url("profiles"), user: "youngster", folder: url("company")),
            shellFile: url("home/.zshrc"), data: url("home/data"), caches: url("home/caches"),
            claudeVersion: { [unowned self] in version },
            starts: { [unowned self] program in
                let attributes = try? FileManager.default.attributesOfItem(atPath: program.path)
                started.append("\(program.lastPathComponent) \(attributes?[.posixPermissions] as? Int == 0o755)")
                try? meanwhile()
                return doesStart
            },
            ask: { [unowned self] _ in
                questions += 1
                return answer
            },
            now: Date(timeIntervalSince1970: 1_798_610_000),
            say: { [unowned self] in
                if said.isEmpty { filesAtFirst = files() }
                said.append($0)
            })
    }

    private func install(_ options: Set<Installer.Option> = [], in claudeFolder: String = "home/.claude") throws {
        try installer(claudeFolder: claudeFolder).install(from: url("package"), with: options)
    }

    private static let planIt = "plan it: \(OwnSettings.program) --idea"
    private static let claude = "function claude: \(OwnSettings.program) --effort"

    private static let comesBack = "The status line that you had before comes back when you remove this one."

    private static let ours = [
        ".claude/bin/lowbeam", ".claude/settings.json", ".claude/skills/ai-upgrade/SKILL.md",
        ".claude/skills/build-next/SKILL.md", ".claude/skills/lowbeam/SKILL.md",
    ]

    @Test("Everything is in its place, and only what was asked for")
    func newHome() throws {
        try install()
        #expect(files() == Self.ours)
        #expect(text("home/.claude/bin/lowbeam") == Self.program)
        #expect(text("home/.claude/skills/build-next/SKILL.md") == Self.planIt)
        // It was tried out before it took its place.
        #expect(started == [".lowbeam.new true"])
        let settings = try #require(JSONText(try Data(contentsOf: url("home/.claude/settings.json"))))
        #expect(OwnSettings.hasOurStatusLine(settings))
        #expect(
            said.first == "Lowbeam \(Version.current) is installed. Claude Code shows it below the input field within "
                + "seconds, also in the sessions that are open."
        )
        #expect(said.contains("Added to ~/.claude/settings.json: the status line and its hooks."))
        #expect(
            said.contains(
                "Claude can also say what a session is about, what to build next and which news would help. That costs some "
                    + "cents an hour, and more in a new project. To start it, type /lowbeam turn on the ideas"))
        #expect(said.contains { $0.contains("type /build-next") && $0.contains("/ai-upgrade") })
        #expect(!said.contains(Self.comesBack))
        said = []
        // Once more, and nothing is different.
        let before = text("home/.claude/settings.json")
        try install()
        #expect(files() == Self.ours)
        #expect(text("home/.claude/settings.json") == before)
        #expect(!said.contains { $0.contains("settings.json") })
        #expect(said.last == "To remove it: ~/.claude/bin/lowbeam --uninstall")
    }

    @Test("Nothing is said before all of it is done, because whoever reads only the first line ends the program")
    func firstWord() throws {
        try folder.write("export GREETING=hello\n", to: "home/.zshrc")
        try folder.write(#"{"statusLine": {"type": "command", "command": "mine"}}"#, to: "home/.claude/settings.json")
        try install([.ideas, .highestEffort])
        #expect(filesAtFirst == files())
        #expect(files().count == Self.ours.count + 5)

        said = []
        try installer().uninstall()
        #expect(filesAtFirst == files())
        #expect(said.first?.hasPrefix("Taken out of ~/.claude/settings.json") == true)
    }

    @Test("When somebody else changes the settings meanwhile, it does not say that it is installed")
    func changedMeanwhile() throws {
        meanwhile = { try self.folder.write(#"{"theme": "light"}"#, to: "home/.claude/settings.json") }
        let settings = url("home/.claude/settings.json").resolvingSymlinksInPath()
        #expect(throws: Installer.Failure.hasChanged(settings)) { try install() }
        #expect(said.isEmpty)
        #expect(text("home/.claude/settings.json") == #"{"theme": "light"}"#)
        meanwhile = {}
        try install()
        let backups = files().filter { $0.hasPrefix("data/backups/") }
        #expect(backups.map { text("home/" + $0) } == [#"{"theme": "light"}"#])
        #expect(files().filter { !backups.contains($0) } == Self.ours)
    }

    @Test("The ideas of Claude and the start command come when they are wanted")
    func choices() throws {
        try folder.write("export GREETING=hello", to: "home/.zshrc")
        try folder.write(#"{"topics": "off", "palette": "light"}"#, to: "home/data/config.json")
        try install([.ideas, .highestEffort])
        let config = Configuration(json: try Data(contentsOf: url("home/data/config.json")))
        #expect(config == Configuration(palette: .light, suggestionModel: "sonnet", upgradeModel: "sonnet"))
        #expect(text("home/.claude/bin/claude.zsh") == Self.claude)
        // It says what is on, and not what somebody has turned off.
        #expect(questions == 0)
        #expect(
            said.contains(
                "Claude says what to build next and which news would help. To stop that, type /lowbeam turn off the ideas"
            ))
        let shell = try #require(text("home/.zshrc"))
        #expect(shell.hasPrefix("export GREETING=hello\n# Claude Code starts"))
        #expect(shell.hasSuffix("source ~/.claude/bin/claude.zsh\n"))
        // A new one replaces the start command later, without being asked and without a second line.
        try folder.write("new " + Self.claude, to: "package/claude.zsh")
        try install()
        try install([.highestEffort])
        #expect((text("home/.claude/bin/claude.zsh"), text("home/.zshrc")) == ("new " + Self.claude, shell))
        let backups = files().filter { $0.hasPrefix("data/backups/") }.compactMap { text("home/" + $0) }
        #expect(backups == ["export GREETING=hello"])
    }

    @Test("The user is asked once whether Claude may have ideas, and that costs nothing before there is an answer")
    func question() throws {
        let models = {
            let json = try Data(contentsIfPresent: self.url("home/data/config.json")) ?? Data()
            let configuration = Configuration(json: json)
            return [configuration.topicModel, configuration.suggestionModel, configuration.upgradeModel]
        }
        // Nobody was there, so somebody else is asked the next time.
        try install()
        #expect((questions, text("home/data/config.json")) == (1, nil))
        answer = true
        try install()
        #expect(try (questions, models()) == (2, ["haiku", "sonnet", "sonnet"]))
        try install()
        #expect(questions == 2)
        try install([.noIdeas])
        #expect(try (questions, models()) == (2, [nil, nil, nil]))
        // They have been turned off, which is an answer, too.
        try install([.ideas])
        #expect(try models() == [nil, nil, nil])
        try FileManager.default.removeItem(at: url("home/data/config.json"))
        answer = false
        try install()
        try install()
        #expect(try (questions, models()) == (3, [nil, nil, nil]))
        // Somebody has chosen one of them. That one stays, and nobody asks for the others.
        try folder.write(#"{"topics": "opus"}"#, to: "home/data/config.json")
        try install()
        #expect(try (questions, models()) == (3, ["opus", nil, nil]))
        try install([.ideas])
        #expect(try models() == ["opus", "sonnet", "sonnet"])
    }

    @Test(
        "Settings with nothing in them are no obstacle, as they are none for Claude Code", arguments: ["", " \n\t\n"])
    func blankSettings(text: String) throws {
        try folder.write(text, to: "home/.claude/settings.json")
        try install()
        #expect(self.text("home/.claude/settings.json")?.contains("statusLine") == true)
        try installer().uninstall()
        #expect(self.text("home/.claude/settings.json") == "{}\n")
    }

    @Test("Choices that nobody can read stay as they are, and are no reason not to get a newer version")
    func damagedChoices() throws {
        try folder.write(#"{"icons": false,}"#, to: "home/data/config.json")
        try install()
        #expect(files().contains(".claude/bin/lowbeam") && questions == 0)
        #expect(text("home/data/config.json") == #"{"icons": false,}"#)
        #expect(said.contains { $0.contains("config.json is not valid JSON") && $0.contains("one too many") })
        #expect(!said.contains { $0.contains("Claude says") || $0.contains("Claude can also say") })
    }

    @Test("What somebody had before comes back, whichever way they name their folder")
    func sameFolder() throws {
        let before = #"{"statusLine": {"type": "command", "command": "mine"}}"#
        try folder.write(before, to: "home/real/settings.json")
        try FileManager.default.createSymbolicLink(at: url("home/link"), withDestinationURL: url("home/real"))
        for (first, second) in [("real", "link"), ("link", "real")] {
            try installer(claudeFolder: "home/\(first)").install(from: url("package"))
            try installer(claudeFolder: "home/\(second)").uninstall()
            #expect(text("home/real/settings.json") == before)
        }
    }

    @Test("Where nothing is installed, nothing was removed, and that is what it says")
    func nothingToRemove() throws {
        try installer().uninstall()
        #expect(said == ["Lowbeam is not installed here."])
        // Only the settings still have something of it.
        try install()
        try FileManager.default.removeItem(at: url("home/.claude/bin"))
        try FileManager.default.removeItem(at: url("home/.claude/skills"))
        said = []
        try installer().uninstall()
        #expect(said.count == 2 && said[0].hasPrefix("Taken out of ~/.claude/settings.json"))
        #expect(said[1].hasPrefix("Your data is still in"))
    }

    @Test("With sudo nothing is installed, because everything would belong to somebody else")
    func administrator() {
        var installer = installer()
        installer.isAdministrator = true
        #expect(throws: Installer.Failure.isForEverybody) { try installer.install(from: url("package")) }
        #expect(files().isEmpty && questions == 0)
        #expect(Installer.Failure.isForEverybody.words.contains("without sudo"))
    }

    @Test("Whoever has turned off all hooks is told why there is nothing to see")
    func disabledHooks() throws {
        try folder.write(#"{"disableAllHooks": true}"#, to: "home/.claude/settings.json")
        try install()
        #expect(said[0] == "Lowbeam \(Version.current) is installed, but Claude Code does not show it.")
        #expect(said[1].contains("disableAllHooks") && said[1].contains("~/.claude/settings.json"))
        said = []
        try folder.write(#"{"disableAllHooks": false}"#, to: "home/.claude/settings.json")
        try install()
        #expect(said[0].contains(" is installed. Claude Code shows it below the input field within seconds"))
        #expect(!said.contains { $0.contains("disableAllHooks") })
    }

    /// Writes what a company has set into one of the places for that.
    private func company(_ settings: String, in file: String) throws {
        guard file.hasSuffix(".plist") else { return try folder.write(settings, to: file) }
        let object = try JSONSerialization.jsonObject(with: Data(settings.utf8))
        let list = try PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0)
        try FileManager.default.createDirectory(
            at: url(file).deletingLastPathComponent(), withIntermediateDirectories: true)
        try list.write(to: url(file))
    }

    private static let places = [
        "home/.claude/remote-settings.json", "profiles/com.anthropic.claudecode.plist",
        "profiles/youngster/com.anthropic.claudecode.plist", "company/managed-settings.json",
        "company/managed-settings.d/20-hooks.json",
    ]

    @Test(
        "Whoever works for a company that lets Claude Code show no status line of theirs is told why",
        arguments: places)
    func bans(place: String) throws {
        for (settings, reason) in [
            (
                #""allowManagedHooksOnly": true"#,
                "has set \"allowManagedHooksOnly\", which allows no status line but one"
            ),
            (
                #""disableAllHooks": true, "allowManagedHooksOnly": true"#,
                "has set \"disableAllHooks\", which turns off"
            ),
            (#""statusLine": {"type": "command", "command": "x"}"#, "has a status line of its own"),
        ] {
            try company("{\(settings)}", in: place)
            said = []
            try install()
            #expect(said[0] == "Lowbeam \(Version.current) is installed, but Claude Code does not show it.")
            #expect(said[1].hasPrefix("Your company \(reason)"))
            #expect(said[1].hasSuffix(" Only an administrator of your company can change that."))
            #expect(said.count { $0.contains("Your company") } == 1)
        }
        // It is there all the same, for when that changes.
        #expect(text("home/.claude/settings.json")?.contains(OwnSettings.program) == true)
    }

    @Test(
        "Whoever works for a company that allows no skills of the user is told how to choose without them",
        arguments: [("true", true), (#"["hooks", "skills"]"#, true), (#"["hooks"]"#, false), ("false", false)])
    func bansOnSkills(value: String, isBan: Bool) throws {
        for place in Self.places {
            try? FileManager.default.removeItem(at: url("home/.claude/remote-settings.json"))
            try? FileManager.default.removeItem(at: url("profiles"))
            try company(#"{"strictPluginOnlyCustomization": \#(value)}"#, in: place)
            for options in [Set<Installer.Option>(), [.ideas]] {
                said = []
                try install(options)
                #expect(said[0].contains(" is installed. Claude Code shows it below"))
                #expect(said.count { $0.contains("~/.claude/bin/lowbeam --choices") } == (isBan ? 2 : 0))
                #expect(said.contains { $0.contains("type /lowbeam") } == !isBan)
                #expect(said.contains { $0.contains("type /build-next") } == !isBan)
            }
        }
    }

    @Test("Everything else that a company sets is no reason to worry anybody")
    func harmless() throws {
        for place in Self.places {
            try company(
                #"{"allowManagedHooksOnly": false, "disableAllHooks": false, "statusLine": "x", "model": "opus"}"#,
                in: place)
        }
        try install()
        #expect(!said.contains { $0.contains("company") || $0.contains("does not show it") })
    }

    @Test("Claude Code also takes the word for yes, and so does this")
    func bansInWords() throws {
        try company(#"{"allowManagedHooksOnly": "True"}"#, in: "company/managed-settings.json")
        try install()
        #expect(said[1].contains("has set \"allowManagedHooksOnly\""))
        said = []
        try company(
            #"{"allowManagedHooksOnly": "false", "strictPluginOnlyCustomization": "true"}"#,
            in: "company/managed-settings.json")
        try install()
        #expect(said[0].contains("Claude Code shows it below"))
        #expect(said.contains { $0.contains("There is no /lowbeam here") })
    }

    @Test("What is turned off, hidden or for somebody else on this Mac does not count")
    func otherFiles() throws {
        let ban = #"{"allowManagedHooksOnly": true}"#
        try folder.write(ban, to: "company/managed-settings.d/old.json.off")
        try folder.write(ban, to: "company/managed-settings.d/.10-hooks.json")
        try company(ban, in: "profiles/somebody/com.anthropic.claudecode.plist")
        try install()
        #expect(said[0].contains("Claude Code shows it below"))
    }

    @Test("Of several sources only the first counts that sets anything, unless it says that they all do")
    func ranking() throws {
        let isBanned = {
            self.said = []
            try self.install()
            return self.said[0].contains("does not show it")
        }
        try company(#"{"allowManagedHooksOnly": true}"#, in: "company/managed-settings.json")
        try company(#"{"managedSourcesBehavior": "first-wins"}"#, in: "home/.claude/remote-settings.json")
        #expect(try isBanned())
        try company(#"{"model": "opus"}"#, in: "profiles/com.anthropic.claudecode.plist")
        #expect(try !isBanned())
        try company(
            #"{"model": "opus", "managedSourcesBehavior": "merge"}"#, in: "profiles/com.anthropic.claudecode.plist")
        #expect(try isBanned())
        try company(#"{"model": "opus"}"#, in: "home/.claude/remote-settings.json")
        #expect(try !isBanned())
    }

    @Test("Of the files of a company, the later ones count more, and of two profiles that of the user")
    func laterFiles() throws {
        try company(#"{"allowManagedHooksOnly": true}"#, in: "company/managed-settings.json")
        try company(#"{"allowManagedHooksOnly": true}"#, in: "company/managed-settings.d/10-a.json")
        try company(#"{"allowManagedHooksOnly": false}"#, in: "company/managed-settings.d/20-b.json")
        try install()
        #expect(said[0].contains("Claude Code shows it below"))
        try company(#"{"allowManagedHooksOnly": false}"#, in: "profiles/com.anthropic.claudecode.plist")
        try company(#"{"allowManagedHooksOnly": true}"#, in: "profiles/youngster/com.anthropic.claudecode.plist")
        said = []
        try install()
        #expect(said[0].contains("does not show it"))
    }

    @Test("When something is in the way, nothing at all has changed, and it says what it is")
    func obstacles() throws {
        let failure = { (prepare: () throws -> Void) in
            try? FileManager.default.removeItem(at: self.url("home"))
            try prepare()
            let before = self.files()
            defer { #expect(self.files() == before) }
            return try #require(#expect(throws: Installer.Failure.self) { try self.install([.highestEffort]) })
        }
        let (version, settings) = (version, url("home/.claude/settings.json"))
        #expect(try failure { self.version = nil } == .noClaudeCode)
        #expect(try failure { self.version = "" } == .noClaudeCode)
        #expect(try failure { self.version = "2.1.335 (Claude Code)" } == .oldClaudeCode("2.1.335"))
        self.version = version
        let broken = settings.resolvingSymlinksInPath()
        for text in ["{", "[]", #"{"a": 1,}"#, #"{"hooks": []}"#] {
            #expect(try failure { try folder.write(text, to: "home/.claude/settings.json") } == .isUnreadable(broken))
            #expect(self.text("home/.claude/settings.json") == text)
        }
        // Another program can have made them, and taken away the permission to change them.
        for path in ["home/.claude/settings.json", "home/.zshrc"] {
            for permissions in [(file: 0o444, folder: 0o755), (file: 0o644, folder: 0o555)] {
                let file = url(path).resolvingSymlinksInPath()
                let folder = file.deletingLastPathComponent().path
                let setPermissions = { (value: Int, path: String) in
                    try FileManager.default.setAttributes([.posixPermissions: value], ofItemAtPath: path)
                }
                #expect(
                    try failure {
                        try self.folder.write("{}", to: path)
                        try setPermissions(permissions.file, file.path)
                        try setPermissions(permissions.folder, folder)
                    } == .isProtected(file))
                try setPermissions(0o755, folder)
            }
        }
        // The commands and the program need a place, too.
        let system = FileManager.default
        for (name, content) in [("skills", "lowbeam/SKILL.md"), ("bin", "lowbeam")] {
            let folder = url("home/.claude/\(name)")
            for prepare in [
                {
                    try system.createDirectory(
                        at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o555])
                },
                { try system.createSymbolicLink(atPath: folder.path, withDestinationPath: "/nowhere/at/all") },
            ] {
                #expect(
                    try failure {
                        try system.createDirectory(at: url("home/.claude"), withIntermediateDirectories: true)
                        try prepare()
                    } == .isProtected(folder.appending(path: content)))
            }
        }
        try? FileManager.default.removeItem(at: url("home"))
        try folder.write("{", to: "home/data/config.json")
        #expect(throws: Configuration.Failure.isDamaged) { try install([.ideas]) }
        #expect(files() == ["data/config.json"])
        try FileManager.default.removeItem(at: url("package/skills/ai-upgrade"))
        #expect(try failure {} == .isMissing(url("package/skills/ai-upgrade/SKILL.md")))
        #expect(said.isEmpty)
    }

    @Test("A program that does not start here does not take the place of the one that does")
    func brokenProgram() throws {
        try install()
        try folder.write("another program", to: "download/lowbeam")
        doesStart = false
        #expect(throws: Installer.Failure.doesNotStart) { try install() }
        #expect(text("home/.claude/bin/lowbeam") == Self.program)
        #expect(files() == Self.ours)
    }

    @Test("Whatever was there before is there again when it is gone, and what it has kept as well")
    func uninstall() throws {
        let settings = "{\n    \"statusLine\": {\"command\": \"mine\"},\n    \"theme\": \"dark\"\n}\n"
        for shell in ["", "alias a=b\n", "alias a=b", "\n\n# end\n\n"] {
            try folder.write(settings, to: "home/.claude/settings.json")
            try folder.write(shell, to: "home/.zshrc")
            try folder.write("theirs", to: "home/.claude/skills/build-next/notes.txt")
            try install([.highestEffort])
            #expect(said.contains(Self.comesBack))
            try folder.write("costs", to: "home/data/costs.json")
            try folder.write("some", to: "home/caches/a.json")
            try installer().uninstall()
            #expect(text("home/.claude/settings.json") == settings)
            #expect(text("home/.zshrc") == shell)
            // Empty folders do not stay behind, either.
            #expect(!FileManager.default.fileExists(atPath: url("home/.claude/bin").path))
            #expect(!FileManager.default.fileExists(atPath: url("home/.claude/skills/ai-upgrade").path))
            #expect(!FileManager.default.fileExists(atPath: url("home/data/former").path))
            let rest = files().filter { !$0.hasPrefix("data/backups/") }
            #expect(
                rest == [".claude/settings.json", ".claude/skills/build-next/notes.txt", ".zshrc", "data/costs.json"])
            #expect(said.last?.contains("Your data is still in") == true)
        }
    }

    @Test("The start command goes, too, when somebody has moved it or changed what stands above it")
    func movedStartLine() throws {
        try install([.highestEffort])
        let line = try #require(text("home/.zshrc")?.split(separator: "\n").last)
        try folder.write("# mine\n\(line)\nalias a=b\n", to: "home/.zshrc")
        try installer().uninstall()
        #expect(text("home/.zshrc") == "# mine\nalias a=b\n")
    }

    @Test("A .zshrc can be written in any way, and stays as it is but for the start command")
    func otherCharacters() throws {
        let content = Data("export NAME=Ren".utf8) + [0xE9] + Data("e\r\n\talias a=b\n".utf8)
        try FileManager.default.createDirectory(at: url("home"), withIntermediateDirectories: true)
        try content.write(to: url("home/.zshrc"))
        try install([.highestEffort])
        let shell = try Data(contentsOf: url("home/.zshrc"))
        #expect(shell.starts(with: content) && shell.count > content.count)
        try installer().uninstall()
        #expect(try Data(contentsOf: url("home/.zshrc")) == content)
    }

    @Test("What cannot be taken out of one file stays in all of them")
    func protectedUninstall() throws {
        try install([.highestEffort])
        let (before, shell) = (files(), url("home/.zshrc"))
        let settings = text("home/.claude/settings.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: shell.path)
        #expect(throws: Installer.Failure.isProtected(shell.resolvingSymlinksInPath())) { try installer().uninstall() }
        #expect(files() == before)
        #expect(text("home/.claude/settings.json") == settings)
    }

    @Test("What somebody else has made under the same name stays as it is")
    func namesakes() throws {
        let theirs = [".claude/bin/claude.zsh", ".claude/skills/build-next/SKILL.md"]
        for path in theirs + [".claude/bin/lowbeam"] {
            try? FileManager.default.removeItem(at: url("home"))
            try folder.write("theirs", to: "home/" + path)
            #expect(throws: Installer.Failure.isInTheWay(url("home/" + path))) { try install([.highestEffort]) }
            #expect(files() == [path])
        }
        try FileManager.default.removeItem(at: url("home"))
        // Nobody has asked for the start command, so this one is not in its way.
        try folder.write("theirs", to: "home/" + theirs[0])
        try install()
        try folder.write("theirs", to: "home/" + theirs[1])
        said = []
        try installer().uninstall()
        let rest = files().filter { !$0.hasPrefix("data/backups/") }
        #expect(rest == [theirs[0], ".claude/settings.json", theirs[1]])
        #expect(theirs.allSatisfy { text("home/" + $0) == "theirs" })
        #expect(said.contains("Removed: ~/.claude/bin/lowbeam, /lowbeam, /ai-upgrade."))
    }

    @Test("When something cannot be removed, nothing is, and it says what it is")
    func protectedFiles() throws {
        try install([.highestEffort])
        let before = files()
        let settings = text("home/.claude/settings.json")
        for path in ["home/.claude/bin", "home/.claude/skills/ai-upgrade"] {
            let permissions = {
                try FileManager.default.setAttributes([.posixPermissions: $0], ofItemAtPath: self.url(path).path)
            }
            try permissions(0o555)
            defer { try? permissions(0o755) }
            let failure = #expect(throws: Installer.Failure.self) { try installer().uninstall() }
            #expect(failure?.words.contains(path) == true)
            #expect(files() == before && text("home/.claude/settings.json") == settings)
        }
    }

    @Test("What comes back is what was there when it was installed last, also when somebody has taken it out by hand")
    func removedByHand() throws {
        try folder.write(#"{"statusLine": {"command": "mine"}}"#, to: "home/.claude/settings.json")
        try install()
        // An update is no reason to forget it.
        try install()
        #expect(text("home/data/former" + url("home/.claude").path + "/statusLine.json") == #"{"command": "mine"}"#)
        try folder.write(#"{"theme": "dark"}"#, to: "home/.claude/settings.json")
        try install()
        try installer().uninstall()
        #expect(text("home/.claude/settings.json") == #"{"theme": "dark"}"#)
    }

    @Test("Everything that comes with the program calls it, by which the installer knows its own files")
    func ownFiles() throws {
        let package = (1...4).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        for path in ["claude.zsh"] + ["ai-upgrade", "build-next", "lowbeam"].map({ "skills/\($0)/SKILL.md" }) {
            let text = try String(contentsOf: package.appending(path: path), encoding: .utf8)
            #expect(text.contains(OwnSettings.program))
        }
    }

    @Test("Where nothing is installed, there is nothing to take away")
    func uninstallNothing() throws {
        try installer().uninstall()
        #expect(files().isEmpty)
        try folder.write("{", to: "home/.claude/settings.json")
        #expect(throws: Installer.Failure.self) { try installer().uninstall() }
        #expect(files() == [".claude/settings.json"])
        // Somebody else's status line is none of its business.
        let other = #"{"statusLine": {"command": "mine"}}"#
        try folder.write(other, to: "home/.claude/settings.json")
        try installer().uninstall()
        #expect(text("home/.claude/settings.json") == other)
    }

    @Test("Settings in another folder have their own, and the program stays as long as the usual ones need it")
    func otherFolder() throws {
        try install(in: "work")
        #expect(files() == [".claude/bin/lowbeam"])
        try install([.highestEffort])
        let shell = text("home/.zshrc")
        #expect(text("work/skills/build-next/SKILL.md") == Self.planIt)
        let own = { self.files().filter { !$0.hasPrefix("data/backups/") } }
        let everything = own()
        said = []
        try installer(claudeFolder: "work").uninstall()
        #expect(said.first?.contains("work/settings.json: the status line and its hooks.") == true)
        #expect(
            said.dropFirst() == [
                "Removed: /lowbeam, /build-next, /ai-upgrade.",
                "The program stays, because the settings in ~/.claude need it.",
                "To remove it there, too: CLAUDE_CONFIG_DIR= ~/.claude/bin/lowbeam --uninstall",
            ])
        #expect(text("work/settings.json") == "{}\n")
        #expect(text("work/skills/build-next/SKILL.md") == nil)
        // Nothing has changed for the others, and the start command is for all of them.
        #expect(own() == everything)
        #expect(text("home/.zshrc") == shell)
        try installer().uninstall()
        #expect(own() == [".claude/settings.json", ".zshrc"])
        // Each file that has changed has a backup of its own, although all of this was within a second.
        let backups = files().filter { $0.hasPrefix("data/backups/") }
        #expect(backups.count == 3)
        #expect(
            backups.allSatisfy {
                $0.wholeMatch(of: /data\/backups\/202612\d\dT\d{4}20-(2-)?(settings\.json|zshrc)/) != nil
            })
    }

    @Test("Whoever removes it in the usual folder breaks nothing in another one, and is told how to remove it there")
    func onlyInAnotherFolder() throws {
        try folder.write(#"{"statusLine": {"command": "mine"}}"#, to: "work/settings.json")
        try install(in: "work")
        let command = "CLAUDE_CONFIG_DIR='\(url("work").path)' ~/.claude/bin/lowbeam --uninstall"
        #expect(said.last == "To remove it: " + command)
        let settings = text("work/settings.json")
        for isInBoth in [false, true] {
            if isInBoth { try install() }
            said = []
            try installer().uninstall()
            #expect(files().contains(".claude/bin/lowbeam") && text("work/settings.json") == settings)
            #expect(
                said.suffix(2) == [
                    "The program stays, because the settings in \(url("work").path) need it.",
                    "To remove it there, too: " + command,
                ])
        }
        // Its commands get as new as the program, wherever somebody installs that.
        try folder.write("new: \(OwnSettings.program) --idea", to: "package/skills/build-next/SKILL.md")
        try folder.write("theirs", to: "work/skills/ai-upgrade/SKILL.md")
        try install()
        #expect(text("work/skills/build-next/SKILL.md") == "new: \(OwnSettings.program) --idea")
        #expect(text("work/skills/ai-upgrade/SKILL.md") == "theirs")
        try installer().uninstall()
        try installer(claudeFolder: "work").uninstall()
        #expect(text("work/settings.json") == #"{"statusLine": {"command": "mine"}}"#)
        #expect(!files().contains(".claude/bin/lowbeam"))
        #expect(!FileManager.default.fileExists(atPath: url("home/data/former").path))
        // The usual folder needs no note: everybody knows where that is.
        for folder in ["other", "home/.claude"] { try install(in: folder) }
        try FileManager.default.removeItem(at: url("home/data"))
        try installer(claudeFolder: "other").uninstall()
        #expect(files().contains(".claude/bin/lowbeam"))
    }

    @Test("A folder that is a link to the usual one is the usual one")
    func linkedFolder() throws {
        try FileManager.default.createDirectory(at: url("work"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: url("home"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: url("home/.claude"), withDestinationURL: url("work"))
        try install(in: "work")
        #expect(said.last == "To remove it: ~/.claude/bin/lowbeam --uninstall")
        try installer(claudeFolder: "work").uninstall()
        #expect(!said.contains { $0.contains("The program stays") })
        #expect(text("work/settings.json") == "{}\n" && text("work/bin/lowbeam") == nil)
    }

    @Test("A start command that somebody has turned off is there again when they ask for it")
    func commentedStartLine() throws {
        try install([.highestEffort])
        let shell = try #require(text("home/.zshrc"))
        let line = try #require(shell.split(separator: "\n").last)
        try folder.write("#" + line + "\n", to: "home/.zshrc")
        try install()
        #expect(text("home/.zshrc") == "#" + line + "\n")
        said = []
        try install([.highestEffort])
        #expect(text("home/.zshrc")?.hasSuffix("\n" + line + "\n") == true)
        #expect(said.contains { $0.contains("which counts in every new window with zsh") })
    }

    @Test("What goes wrong in the system is told in its own words")
    func words() {
        let other = CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: "/a/settings.json"])
        #expect(other.words == other.localizedDescription)
    }
}
