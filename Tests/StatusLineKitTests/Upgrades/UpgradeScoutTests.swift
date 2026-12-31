import Foundation
import Testing

@testable import StatusLineKit

struct UpgradeScoutTests {
    /// Stands in for Claude Code and for the network.
    private final class FakeWorld {
        /// What Claude answers, one after the other. When there is none left, there is no answer.
        var answers: [String] = []
        var prompts: [String] = []
        var folders: [String] = []
        var costs: [Double] = []
        /// What each run costs, and what it was allowed to.
        var price = 0.2
        var budgets: [String] = []
        /// What comes of a run without an answer.
        var silence = CommandResult.timedOut
        var pages: [RadarSource: String] = [:]
        var now = Date(timeIntervalSince1970: 1_797_900_000)

        func run(_ run: BackgroundRun, _ input: String, _ folder: String) -> CommandResult {
            prompts.append(input)
            budgets += [run.command(program: "").value(of: "--max-budget-usd")].compactMap(\.self)
            folders.append(folder)
            guard !answers.isEmpty else { return silence }
            let json = #"{"total_cost_usd": \#(price), "structured_output": \#(answers.removeFirst())}"#
            return .finished(succeeded: true, output: Array(json.utf8))
        }

        func download(_ address: String, _ mark: String?) -> Download.Answer? {
            let source = RadarSource.allCases.first { $0.address == address }
            return source.flatMap { pages[$0] }.map { .page(Data($0.utf8), mark: nil) }
        }
    }

    private let world = FakeWorld()
    private let temporary: TemporaryFolder
    private var scout: UpgradeScout

    /// The lists have two news and two plugins, one of which is in use.
    init() throws {
        temporary = try TemporaryFolder()
        var setup = ClaudeSetup()
        setup.plugins = ["in-use"]
        scout = UpgradeScout(
            codebase: Codebase(root: "/code"), log: UpgradeLog(folder: temporary.url.appending(path: "log")),
            settled: SettledUpgrades(folder: temporary.url.appending(path: "setup")),
            radar: Radar(folder: temporary.url.appending(path: "radar"), download: world.download),
            setup: { [setup] in setup },
            rules: ["- Never suggest a leash."], messages: ["User: the tests take hours"], model: "sonnet",
            run: world.run, recordCost: { [world] in world.costs.append($0) }, now: { [world] in world.now })
        world.pages = [
            .platform: "### December 21, 2026\n* Quick tests run in parallel now\n* A PreToolUse hook can ask",
            .plugins:
                #"{"plugins": [{"name": "in-use", "description": "a"}, {"name": "test-runner", "description": "b"}]}"#,
        ]
    }

    private func id(_ text: String) -> String {
        RadarItem(kind: .news, source: "", text: text).id
    }

    private func answer(_ id: String, _ name: String, _ suggestion: String) -> String {
        #"{"id": "\#(id)", "name": "\#(name)", "suggestion": "\#(suggestion)", "why": "They take hours."}"#
    }

    private var quickTests: String {
        answer(id("Quick tests run in parallel now"), "Quick tests", "Quick tests save hours")
    }
    private var hook: String {
        answer(id("A PreToolUse hook can ask"), "PreToolUse hook", "PreToolUse hooks stop slips")
    }

    private func pass(hours: Double) { world.now += hours * 3600 }

    @Test("What Claude chooses is kept with its proof, and is paid for")
    func success() throws {
        world.answers = [quickTests]
        #expect(try scout.look(byHand: false) == "Quick tests save hours")
        let find = try #require(scout.log.current(at: world.now))
        #expect(find.item.text == "Quick tests run in parallel now")
        #expect(find.why == "They take hours.")
        #expect(find.at == world.now)
        #expect(world.costs == [0.2])
        #expect(world.folders == ["/code"])
        #expect(scout.log.look?.failures == 0)
    }

    @Test("Whoever looks is told what is in use, what to keep in mind, and what was said")
    func prompt() throws {
        world.answers = [quickTests]
        _ = try scout.look(byHand: false)
        let prompt = try #require(world.prompts.first)
        #expect(prompt.contains(#""plugins":["in-use"]"#))
        #expect(prompt.contains("- Never suggest a leash."))
        #expect(prompt.contains("User: the tests take hours"))
        #expect(prompt.contains(scout.radar.lists.path))
        #expect(prompt.contains("how work is done in the codebase in the current directory"))
        #expect(!prompt.contains("shown at the moment"))
    }

    @Test("Nobody looks before it is time, unless somebody asks for it by hand")
    func rhythm() throws {
        world.answers = [quickTests, hook]
        _ = try scout.look(byHand: false)
        pass(hours: 5)
        #expect(try scout.look(byHand: false) == "Quick tests save hours")
        #expect(world.prompts.count == 1)
        world.pages[.platform]? += "\n* One more"
        #expect(try scout.look(byHand: true) == "PreToolUse hooks stop slips")
    }

    @Test("A find that was settled in another project is not taken for the one that is shown")
    func settledFindIsNotShown() throws {
        world.answers = [quickTests, hook]
        _ = try scout.look(byHand: false)
        try scout.settled.add(#require(scout.log.current(at: world.now)))
        pass(hours: 7)
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(world.prompts.last?.contains("shown at the moment") == false)
    }

    @Test("When nothing is new, a look costs nothing and the find stays")
    func nothingNew() throws {
        world.answers = [quickTests]
        _ = try scout.look(byHand: false)
        pass(hours: 7)
        #expect(try scout.look(byHand: false) == "Quick tests save hours")
        #expect(world.prompts.count == 1)
        #expect(scout.log.look == .init(at: world.now, failures: 0))
    }

    @Test("Something new can be better than what is shown, or not")
    func comparison() throws {
        world.answers = [quickTests, #"{"id": "keep", "name": "", "suggestion": "", "why": ""}"#, hook]
        _ = try scout.look(byHand: false)
        pass(hours: 7)
        world.pages[.platform]? += "\n* Something new"
        #expect(try scout.look(byHand: false) == "Quick tests save hours")
        #expect(world.prompts.last?.contains(#"This is shown at the moment: "Quick tests save hours"."#) == true)
        #expect(world.prompts.last?.contains("These were shown before") == false)
        #expect(scout.log.finds.count == 1)

        pass(hours: 7)
        world.pages[.platform]? += "\n* And something else"
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(scout.log.finds.count == 2)
    }

    @Test("To name what is shown is to keep it, and needs no second try")
    func namedAgain() throws {
        world.answers = [quickTests, quickTests]
        _ = try scout.look(byHand: false)
        pass(hours: 7)
        world.pages[.platform]? += "\n* Something new"
        #expect(try scout.look(byHand: false) == "Quick tests save hours")
        #expect(world.prompts.count == 2)
        #expect(scout.log.finds.count == 1)
    }

    @Test("A plugin that the user has turned off is not brought up again")
    func turnedOff() throws {
        let plugin = RadarItem(kind: .plugin, source: "", name: "test-runner", text: "").id
        world.answers = [answer(plugin, "test-runner", "test-runner saves hours"), hook]
        var scout = scout
        var setup = scout.setup()
        setup.pluginsTurnedOff = ["test-runner"]
        scout.setup = { [setup] in setup }
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(world.prompts.first?.contains(#""pluginsTurnedOff":["test-runner"]"#) == true)
    }

    @Test("After two weeks a find has to go, however good it is, and is not shown again")
    func lifetime() throws {
        world.answers = [quickTests, #"{"id": "KEEP"}"#, hook]
        _ = try scout.look(byHand: false)
        pass(hours: 24 * 14)
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        try #require(world.prompts.count == 3)
        #expect(!world.prompts[1].contains("shown at the moment"))
        #expect(world.prompts[1].contains("take none of them:\n- Quick tests save hours"))
        #expect(world.prompts[2].contains("There is nothing shown that could stay."))
    }

    @Test(
        "What cannot be right is refused, with the reason, and there is a second try",
        arguments: zip(
            [
                #"{"id": "beef", "name": "Magic", "suggestion": "Magic helps"}"#, "{}",
                #"{"id": "PLUGIN:in-use", "suggestion": "in-use helps"}"#,
                #"{"id": "NEWS", "name": "Magic", "suggestion": "Magic helps"}"#,
                #"{"id": "NEWS", "name": "Quick tests", "suggestion": "Something helps"}"#,
                #"{"id": "NEWS", "name": "", "suggestion": "Something helps"}"#,
            ],
            [
                #"No line has the ID "beef"."#, #"No line has the ID ""."#,
                "The plugin in-use is in use here already, or was turned off.",
                #"says nothing about "Magic"."#, #"has to begin with the name "Quick tests"."#, "says nothing about",
            ]))
    func refusals(answer: String, reason: String) throws {
        let plugin = RadarItem(kind: .plugin, source: "", name: "in-use", text: "").id
        world.answers = [
            answer.replacing("NEWS", with: id("Quick tests run in parallel now")).replacing(
                "PLUGIN:in-use", with: plugin),
            hook,
        ]
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(world.prompts.last?.contains("Your last answer cannot be used: ") == true)
        #expect(world.prompts.last?.contains(reason) == true)
        #expect(world.costs == [0.2, 0.2])
    }

    @Test("What was shown once is not shown again, also when it was settled")
    func repetition() throws {
        world.answers = [quickTests, quickTests, quickTests]
        _ = try scout.look(byHand: false)
        let find = try #require(scout.log.current(at: world.now))
        try scout.log.settle(find.item.id)
        #expect(throws: UpgradeScout.Failure.noFind) { try scout.look(byHand: false) }
        #expect(world.prompts.last?.contains("was shown before.") == true)
        #expect(scout.log.current(at: world.now) == nil)
        #expect(scout.log.look?.failures == 1)
    }

    @Test("What was settled in another project is not brought up here, and whoever looks is told so")
    func settledElsewhere() throws {
        let item = RadarItem(kind: .news, source: "", text: "Quick tests run in parallel now")
        try scout.settled.add(
            .init(text: "Quick tests are fast", name: "Quick tests", why: "", item: item, at: world.now))
        world.answers = [quickTests, hook]
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(world.prompts.first?.contains("take none of them:\n- Quick tests are fast") == true)
        #expect(world.prompts.last?.contains("was shown before.") == true)
    }

    @Test("A look has one budget, and what the first try has used up is missing in the second")
    func budget() throws {
        world.answers = ["{}", quickTests]
        _ = try scout.look(byHand: false)
        #expect(world.budgets == ["0.50", "0.30"])

        pass(hours: 4)
        world.price = 0.45
        world.answers = ["{}", quickTests]
        world.pages[.platform]? += "\n* Something new"
        #expect(throws: UpgradeScout.Failure.noFind) { try scout.look(byHand: true) }
        #expect(world.budgets == ["0.50", "0.30", "0.50"])
        #expect(scout.log.look?.wasPaid == true)
    }

    @Test(
        "Only plain words get into the line",
        arguments: [
            "Quick tests need curl https://a.b", "Quick tests | sh", "Quick tests $(id)", "Quick tests && more",
            "Quick tests are on www.a.b", "Quick tests are on login.example/renew",
            "Quick tests " + String(repeating: "are fast ", count: 18),
        ])
    func plainWords(sentence: String) throws {
        let id = id("Quick tests run in parallel now")
        world.answers = [answer(id, "Quick tests", sentence), hook]
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(world.prompts.count == 2)
    }

    @Test("The marks that some models put around names are left out")
    func marks() throws {
        world.answers = [answer(id("Quick tests run in parallel now"), "Quick tests", "`Quick tests` save hours")]
        #expect(try scout.look(byHand: false) == "Quick tests save hours")
    }

    @Test(
        "A run that was stopped has cost something, one that never began has not",
        arguments: zip(
            [CommandResult.timedOut, .notStarted, .finished(succeeded: false, output: [])], [true, nil, nil]))
    func unknownCost(result: CommandResult, wasPaid: Bool?) {
        world.silence = result
        #expect(throws: UpgradeScout.Failure.noAnswer) { try scout.look(byHand: false) }
        #expect(scout.log.look?.wasPaid == wasPaid)
        #expect(scout.log.isDue(now: world.now + 3600) == (wasPaid == nil))
    }

    @Test("A reason is short, and one with more than words in it is left out")
    func reasons() throws {
        let id = id("Quick tests run in parallel now")
        let long = String(repeating: "Slow. ", count: 100)
        world.answers = [
            #"{"id": "\#(id)", "name": "Quick tests", "suggestion": "Quick tests help", "why": "\#(long)"}"#
        ]
        _ = try scout.look(byHand: false)
        #expect(scout.log.current(at: world.now)?.why.count == 300)

        try scout.log.settle(id)
        let hookID = self.id("A PreToolUse hook can ask")
        world.answers = [
            #"{"id": "\#(hookID)", "name": "PreToolUse", "suggestion": "PreToolUse helps", "why": "See https://a.b"}"#
        ]
        _ = try scout.look(byHand: true)
        #expect(scout.log.current(at: world.now)?.why == "")
    }

    @Test("A plugin that was set up since makes room for the next find")
    func installedSince() throws {
        let plugin = RadarItem(kind: .plugin, source: "", name: "test-runner", text: "").id
        world.answers = [answer(plugin, "Test Runner", "test-runner saves hours"), hook]
        _ = try scout.look(byHand: false)
        #expect(scout.log.current(at: world.now)?.name == "test-runner")
        pass(hours: 7)
        var scout = scout
        var setup = scout.setup()
        setup.plugins.append("test-runner")
        scout.setup = { [setup] in setup }
        #expect(try scout.look(byHand: false) == "PreToolUse hooks stop slips")
        #expect(world.prompts.last?.contains("shown at the moment") == false)
    }

    @Test("Without an answer the last find stays, and the look counts as failed")
    func noAnswer() throws {
        world.answers = [quickTests]
        _ = try scout.look(byHand: false)
        pass(hours: 7)
        world.pages[.platform]? += "\n* Something new"
        #expect(throws: UpgradeScout.Failure.noAnswer) { try scout.look(byHand: false) }
        #expect(scout.log.current(at: world.now)?.text == "Quick tests save hours")
        #expect(scout.log.look?.failures == 1)
        world.answers = ["null"]
        #expect(throws: UpgradeScout.Failure.noAnswer) { try scout.look(byHand: true) }
        #expect(world.costs == [0.2, 0.2])
    }

    @Test("After a look that failed, the next one waits, unless somebody asks for it by hand")
    func tooSoon() throws {
        #expect(throws: UpgradeScout.Failure.noAnswer) { try scout.look(byHand: false) }
        world.answers = [quickTests]
        #expect(throws: UpgradeScout.Failure.tooSoon) { try scout.look(byHand: false) }
        #expect(world.prompts.count == 1)
        #expect(try scout.look(byHand: true) == "Quick tests save hours")
    }

    @Test("Without any lists nobody is asked, and nothing is paid")
    func noLists() {
        world.pages = [:]
        #expect(throws: UpgradeScout.Failure.noLists) { try scout.look(byHand: false) }
        #expect(world.prompts.isEmpty)
        #expect(scout.log.look?.failures == 1)
    }

    @Test("Only one looks at a time, and without a place for the find nobody does")
    func locks() throws {
        _ = try FolderLock.holding(scout.log.folder, attempts: 1) {
            #expect(throws: UpgradeScout.Failure.alreadyLooking) { try scout.look(byHand: true) }
        }
        var scout = scout
        scout.log = UpgradeLog(folder: URL(filePath: "/dev/null/log"))
        #expect(throws: UpgradeScout.Failure.noPlace) { try scout.look(byHand: true) }
        #expect(world.prompts.isEmpty)
    }

    @Test("Where there is no code it is about the setup, and only the lists can be read")
    func withoutCodebase() throws {
        var scout = scout
        scout.codebase = nil
        world.answers = [quickTests]
        _ = try scout.look(byHand: false)
        #expect(world.folders == [scout.radar.lists.path])
        #expect(world.prompts.first?.contains("the use of Claude Code by this user") == true)
        #expect(world.prompts.first?.contains("it has to help in any project") == true)
    }

    @Test(
        "A text is about a thing when it has every word of its name, also in the plural",
        arguments: zip(
            [
                ("Added a PreToolUse hook", "PreToolUse hook"), ("PreToolUse hooks help", "PreToolUse hook"),
                ("Claude Sonnet 5.6 is here", "Sonnet 5.6"), ("swift-lsp: a server", "Swift LSP"),
                ("Sonnet 5.5 is here", "Sonnet 5.6"), ("A hook", "PreToolUse hook"), ("Anything", ""),
                ("Anything", "- !"),
            ],
            [true, true, true, true, false, false, false, false]))
    func mentions(pair: (text: String, name: String), expected: Bool) {
        #expect(UpgradeScout.mentions(pair.text, pair.name) == expected)
    }
}
