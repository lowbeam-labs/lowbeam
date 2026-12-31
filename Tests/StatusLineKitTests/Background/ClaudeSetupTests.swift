import Foundation
import Testing

@testable import StatusLineKit

struct ClaudeSetupTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
    }

    private func setup(project: String? = "app", version: String? = "2.1.355 (Claude Code)\n") -> ClaudeSetup {
        ClaudeSetup(
            claudeFolder: temporary.url.appending(path: "home/.claude"), home: temporary.url.appending(path: "home"),
            project: project.map { temporary.url.appending(path: $0).path }, version: version)
    }

    @Test("Everything for all projects and for this one, by name, in order and once")
    func names() throws {
        try temporary.write(
            #"{"enabledPlugins": {"swift-lsp@official": true, "off@official": false}, "hooks": {"Stop": [], "PreToolUse": []}}"#,
            to: "home/.claude/settings.json")
        try temporary.write(
            #"{"enabledPlugins": {"web@team": true, "swift-lsp@official": true}}"#, to: "app/.claude/settings.json")
        try temporary.write(#"{"hooks": {"Stop": [], "SessionStart": []}}"#, to: "app/.claude/settings.local.json")
        try temporary.write("", to: "home/.claude/skills/build-next/SKILL.md")
        try temporary.write("", to: "home/.claude/skills/unfinished/notes.md")
        try temporary.write("", to: "app/.claude/commands/deploy.md")
        try temporary.write("", to: "app/.claude/commands/notes.txt")
        try temporary.write("", to: "home/.claude/agents/reviewer.md")
        try temporary.write(
            #"{"mcpServers": {"xcode": {}}, "projects": {"\#(temporary.url.path)/app": {"mcpServers": {"maps": {}}}}}"#,
            to: "home/.claude.json")
        try temporary.write(#"{"mcpServers": {"weather": {}, "xcode": {}}}"#, to: "app/.mcp.json")

        let setup = setup()
        #expect(setup.version == "2.1.355")
        #expect(setup.plugins == ["swift-lsp", "web"])
        #expect(setup.pluginsTurnedOff == ["off"])
        #expect(setup.hooks == ["PreToolUse", "SessionStart", "Stop"])
        #expect(setup.skills == ["build-next"])
        #expect(setup.commands == ["deploy"])
        #expect(setup.agents == ["reviewer"])
        #expect(setup.mcpServers == ["maps", "weather", "xcode"])
        #expect(self.setup(project: nil).plugins == ["swift-lsp"])
        #expect(self.setup(project: nil).mcpServers == ["xcode"])
    }

    @Test("The servers are found when the folder of the settings is another one, too")
    func movedFolder() throws {
        try temporary.write(#"{"mcpServers": {"xcode": {}}}"#, to: "home/.claude/.claude.json")
        #expect(setup().mcpServers == ["xcode"])
    }

    @Test("No value ever leaves a file, because there are keys among them")
    func values() throws {
        try temporary.write(
            #"""
            {
              "env": {"API_KEY": "sk-secret"}, "apiKeyHelper": "secret.sh",
              "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "curl -H secret"}]}]}
            }
            """#, to: "home/.claude/settings.json")
        try temporary.write(
            #"{"oauthAccount": {"emailAddress": "secret@a.b"}, "mcpServers": {"xcode": {"env": {"TOKEN": "secret"}}}}"#,
            to: "home/.claude.json")
        let text = String(decoding: try JSONEncoder().encode(setup()), as: UTF8.self)
        #expect(text.contains("xcode") && text.contains("Stop"))
        #expect(!text.lowercased().contains("secret"))
        #expect(!text.contains("API_KEY") && !text.contains("TOKEN"))
    }

    @Test("Where nothing is set up, or a file is damaged, there is nothing")
    func nothing() throws {
        #expect(setup(version: nil) == ClaudeSetup())
        try temporary.write("{", to: "home/.claude/settings.json")
        try temporary.write("[]", to: "home/.claude.json")
        #expect(setup(version: "") == ClaudeSetup())
    }
}

struct UserRulesTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
        try FileManager.default.createDirectory(
            at: temporary.url.appending(path: "memory"), withIntermediateDirectories: true)
    }

    @Test("What the user has written, and what Claude has saved beside a conversation")
    func rules() throws {
        let transcript = temporary.url.appending(path: "4d58.jsonl").path
        #expect(UserRules.general(claudeFolder: temporary.url) == nil)
        #expect(UserRules.memory(beside: transcript) == nil)
        #expect(UserRules.memory(beside: nil) == nil)

        try Data("\n- Be brief.\n\n".utf8).write(to: temporary.url.appending(path: "CLAUDE.md"))
        try Data(String(repeating: "a", count: 30_000).utf8).write(
            to: temporary.url.appending(path: "memory/MEMORY.md"))
        #expect(UserRules.general(claudeFolder: temporary.url) == "- Be brief.")
        #expect(UserRules.memory(beside: transcript)?.count == 25_000)
    }
}
