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

    @Test("What has to last longer than a day is not with what is lost after one")
    func lifetimes() {
        #expect(installation.cache.lifetime == 1)
        for cache in [installation.prices.cache, installation.limits.cache, installation.efforts.cache] {
            #expect(cache.lifetime == 60)
        }
    }

    @Test("A configuration that is there and cannot be read is not taken for none")
    func unreadable() throws {
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        #expect(installation.configuration.isDamaged)
    }
}
