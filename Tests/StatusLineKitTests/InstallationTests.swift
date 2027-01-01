import Foundation
import Testing

@testable import StatusLineKit

struct InstallationTests {
    private let home: TemporaryFolder
    private var file: URL { home.url.appending(path: "Library/Application Support/lowbeam/config.json") }

    init() throws {
        home = try TemporaryFolder()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private var installation: Installation { Installation(environment: ["HOME": home.url.path]) }

    @Test("Without a configuration, whatever costs something is turned off, and nobody is told that anything is wrong")
    func noConfiguration() {
        #expect(!installation.configuration.isDamaged)
        #expect(installation.desk == nil && installation.topics == nil && installation.upgrades == nil)
    }

    @Test("Each model that the configuration names turns on what it is for")
    func models() throws {
        try Data(#"{"suggestions": "sonnet", "topics": "haiku"}"#.utf8).write(to: file)
        #expect(installation.desk != nil && installation.topics != nil && installation.upgrades == nil)
    }

    @Test(
        "A ban on traffic counts wherever it is said: in the environment, or in the settings when somebody types a command",
        arguments: [
            ([:], "{}", false), (["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"], "{}", true),
            ([:], #"{"env": {"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}}"#, true),
            (["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": ""], #"{"env": {"OTHER": "1"}}"#, false),
        ] as [([String: String], String, Bool)])
    func offline(environment: [String: String], settings: String, isOffline: Bool) throws {
        let claude = home.url.appending(path: "claude")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try Data(settings.utf8).write(to: claude.appending(path: "settings.json"))
        try Data(#"{"upgrades": "sonnet"}"#.utf8).write(to: file)
        let own = ["HOME": home.url.path, "CLAUDE_CONFIG_DIR": claude.path]
        let installation = Installation(environment: environment.merging(own) { $1 })
        #expect(installation.isOffline == isOffline)
        #expect((installation.upgrades == nil) == isOffline)
    }

    @Test("Nobody is asked about limits that are on no line, or when a company wants no traffic")
    func usage() throws {
        #expect(installation.usage(startedIn: nil) != nil)
        let ban = ["HOME": home.url.path, "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"]
        #expect(Installation(environment: ban).usage(startedIn: nil) == nil)
        try Data(#"{"lines": ["context", "cost"]}"#.utf8).write(to: file)
        #expect(installation.usage(startedIn: nil) == nil)
        try Data(#"{"lines": ["limits"]}"#.utf8).write(to: file)
        #expect(installation.usage(startedIn: nil) != nil)
    }

    @Test("With another folder of settings or another way to sign in, somebody else pays, and no key is in that")
    func accounts() {
        let account = { (environment: [String: String]) in
            Installation(environment: environment.merging(["HOME": home.url.path]) { $1 }).account(startedIn: nil)
        }
        #expect(account([:]) == "")
        #expect(
            account(["CLAUDE_CONFIG_DIR": "/a/claude-work", "ANTHROPIC_API_KEY": "secret"])
                == "/a/claude-work ANTHROPIC_API_KEY")
    }

    @Test("What a run in the background costs is added for whoever it is for")
    func costOfRuns() {
        let today = CostLedger.Day(Date(), calendar: Installation.calendar)
        let look = { (cost: Double) in
            CostLedger.Look(
                session: "a", cost: cost, time: 10, duration: 5, account: installation.account(startedIn: nil))
        }
        for cost in [0.0, 2] { _ = installation.ledger.record(look(cost), on: today) }
        installation.recordCost(1, startedIn: nil)
        #expect(installation.ledger.record(look(2), on: today).account?.cost == 3)
    }

    @Test("Nobody is asked about limits where there cannot be any, also when only the project says so")
    func withoutLogin() throws {
        let key = ["HOME": home.url.path, "ANTHROPIC_API_KEY": "secret"]
        #expect(Installation(environment: key).usage(startedIn: nil) == nil)
        try home.write(#"{"apiKeyHelper": "print secret"}"#, to: "app/.claude/settings.json")
        let project = home.url.appending(path: "app").path
        #expect(installation.usage(startedIn: project) == nil)
        #expect(installation.usage(startedIn: home.url.path) != nil)
        #expect(installation.account(startedIn: project) == " apiKeyHelper")
    }

    @Test("What has to last longer than a day is not with what is lost after one")
    func lifetimes() {
        #expect(installation.cache.lifetime == 1)
        let usage = installation.usage(startedIn: nil)
        for cache in [installation.prices.cache, installation.limits.cache, installation.efforts.cache, usage?.cache] {
            #expect(cache?.lifetime == 60)
        }
    }

    @Test("A configuration that is there and cannot be read is not taken for none")
    func unreadable() throws {
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        #expect(installation.configuration.isDamaged)
    }
}
