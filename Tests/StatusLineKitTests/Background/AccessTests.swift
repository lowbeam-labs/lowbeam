import Foundation
import Testing

@testable import StatusLineKit

struct AccessTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func path(_ name: String) -> String { folder.url.appending(path: name).path }

    private func access(startedIn start: String? = nil) -> Access {
        Access(
            claudeFolder: folder.url.appending(path: "home/.claude"), startedIn: start.map(path), home: path("home"))
    }

    @Test("A run is told how to get to a model, but nobody can read a key among its arguments")
    func arguments() throws {
        var run = BackgroundRun(model: "haiku", effort: "low", budget: 0.05, answer: ["topic"])
        let settings = { run.command(program: "/a b/lowbeam").value(of: "--settings") }
        #expect(settings() == #"{"env":{"CLAUDE_CODE_EFFORT_LEVEL":"low"}}"#)
        try folder.write(
            #"""
            {
              "apiKeyHelper": "echo sk-ant-1", "awsAuthRefresh": "aws sso login", "hooks": {},
              "env": {"ANTHROPIC_API_KEY": "sk-ant-2"},
              "modelOverrides": {"claude-haiku-5-5": "arn:aws:bedrock:us-east-1:1:x/h"}
            }
            """#, to: "home/.claude/settings.json")
        run.access = access()
        #expect(
            settings() == #"{"apiKeyHelper":"'/a b/lowbeam' --sign-in apiKeyHelper","#
                + #""env":{"CLAUDE_CODE_EFFORT_LEVEL":"low"},"#
                + #""modelOverrides":{"claude-haiku-5-5":"arn:aws:bedrock:us-east-1:1:x/h"}}"#)
        #expect(run.command(program: "").arguments.allSatisfy { !$0.contains("sk-ant") && !$0.contains("sso") })
        #expect(run.access.helpers == ["apiKeyHelper": "echo sk-ant-1"])
        #expect(run.access.environment == ["ANTHROPIC_API_KEY": "sk-ant-2"])
    }

    @Test("In a session, the settings of its project count more, those of the user alone most of all")
    func project() throws {
        try folder.write(
            #"{"apiKeyHelper": "own", "awsCredentialExport": "own", "modelOverrides": {"a": "own", "b": "own"}}"#,
            to: "home/.claude/settings.json")
        #expect(access(startedIn: "app").helpers == ["apiKeyHelper": "own", "awsCredentialExport": "own"])
        try folder.write(
            #"{"apiKeyHelper": "shared", "modelOverrides": {"b": "shared", "c": "shared"}, "env": {"KEY": "x"}}"#,
            to: "app/.claude/settings.json")
        #expect(access(startedIn: "app").helpers == ["apiKeyHelper": "shared", "awsCredentialExport": "own"])
        #expect(access(startedIn: "app").models == ["a": "own", "b": "shared", "c": "shared"])
        // Claude Code has passed that on itself.
        #expect(access(startedIn: "app").environment.isEmpty)
        try folder.write(#"{"apiKeyHelper": "personal"}"#, to: "app/.claude/settings.local.json")
        #expect(access(startedIn: "app").helpers["apiKeyHelper"] == "personal")
        try folder.write(#"{"apiKeyHelper": ""}"#, to: "app/.claude/settings.local.json")
        #expect(access(startedIn: "app").helpers == ["awsCredentialExport": "own"])
        // Whoever starts something by hand has not said that they trust the folder.
        #expect(access().helpers["apiKeyHelper"] == "own")
        #expect(access(startedIn: "other").helpers["apiKeyHelper"] == "own")
    }

    @Test("In git, the personal settings are those at the top, and shared ones only count where the session began")
    func repository() throws {
        for folder in ["app/.git", "home/.git"] {
            try FileManager.default.createDirectory(atPath: path(folder), withIntermediateDirectories: true)
        }
        try folder.write(#"{"apiKeyHelper": "shared at the top"}"#, to: "app/.claude/settings.json")
        try folder.write(#"{"apiKeyHelper": "below"}"#, to: "app/part/.claude/settings.local.json")
        #expect(access(startedIn: "app/part").helpers["apiKeyHelper"] == "below")
        try folder.write(#"{"apiKeyHelper": "personal"}"#, to: "app/.claude/settings.local.json")
        #expect(access(startedIn: "app/part").helpers["apiKeyHelper"] == "personal")
        try folder.write(#"{"apiKeyHelper": "home"}"#, to: "home/.claude/settings.local.json")
        #expect(access(startedIn: "home/notes").helpers.isEmpty)
    }

    @Test("Only the settings of the user can name what the headers come from, as in Claude Code")
    func headersHelper() throws {
        try folder.write(#"{"customHeadersHelper": "shared"}"#, to: "app/.claude/settings.json")
        #expect(access(startedIn: "app").headersHelper == nil)
        try folder.write(#"{"customHeadersHelper": "own"}"#, to: "home/.claude/settings.json")
        #expect(access(startedIn: "app").headersHelper == "own")
        // A run does not take it from its settings, so it is not among them.
        #expect(access(startedIn: "app").settings(program: "/p").isEmpty)
        try folder.write(#"{"customHeadersHelper": ""}"#, to: "home/.claude/settings.json")
        #expect(access().headersHelper == nil)
    }

    @Test(
        "What it prints becomes a line for each header, and what is no header is left out",
        arguments: zip(
            [
                #"{"X-Token": "abc", "X-Area": "a b"}"#, #"{"X-Token": "a\nX-Other: b", "X-Area": "ü", "X-Fine": "1"}"#,
                #"{"X-Token": 7}"#, "{}", "", "X-Token: abc",
            ], ["X-Area: a b\nX-Token: abc", "X-Fine: 1", nil, nil, nil, nil]))
    func headers(printed: String, expected: String?) {
        #expect(Access.headers(printed: Data(printed.utf8)) == expected)
    }

    @Test("Where the settings say something else than they should, there is nothing to tell")
    func nothing() throws {
        try folder.write(
            #"{"apiKeyHelper": "", "awsCredentialExport": 7, "modelOverrides": [], "env": "x"}"#,
            to: "home/.claude/settings.json")
        #expect(access() == Access())
    }

    @Test("A shell finds this program and the project wherever they are")
    func quoting() throws {
        try folder.write(#"{"awsCredentialExport": "/bin/keys"}"#, to: "it's $here/.claude/settings.json")
        let text = try #require(
            access(startedIn: "it's $here").settings(program: "/it's $here/a").values.first as? String)
        let result = Command(["/bin/sh", "-c", "printf '%s|' " + text]).run(in: "/", timeout: .seconds(20))
        let words = ["/it's $here/a", "--sign-in", "awsCredentialExport", path("it's $here")]
        #expect(result == .finished(succeeded: true, output: Array(words.map { $0 + "|" }.joined().utf8)))
    }
}
