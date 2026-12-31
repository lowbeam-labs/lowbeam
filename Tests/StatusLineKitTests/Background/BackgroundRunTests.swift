import Foundation
import Testing

@testable import StatusLineKit

struct BackgroundRunTests {
    private func value(of option: String, in run: BackgroundRun) -> String? {
        run.command(program: "/a b/lowbeam").value(of: option)
    }

    @Test("It can do nothing but read, and that only where it is allowed to")
    func permissions() {
        var run = BackgroundRun(model: "haiku", effort: "low", budget: 0.05, answer: ["topic"])
        #expect(run.command(program: "").arguments.first == "claude")
        #expect(
            Set(run.command(program: "").arguments).isSuperset(of: [
                "--print", "--restricted", "--strict-mcp-config", "--no-session-persistence",
                "--disable-slash-commands",
            ]))
        #expect(value(of: "--tools", in: run) == "")
        #expect(value(of: "--model", in: run) == "haiku")
        #expect(value(of: "--max-budget-usd", in: run) == "0.05")

        run.readsFiles = true
        run.otherFolders = ["/a b", "/c"]
        #expect(value(of: "--tools", in: run) == "Read,Grep,Glob")
        #expect(
            run.command(program: "").arguments.filter { ["--add-dir", "/a b", "/c"].contains($0) } == [
                "--add-dir", "/a b", "--add-dir", "/c",
            ])
    }

    @Test("Whoever can read is told what to leave alone")
    func restrictions() throws {
        var run = BackgroundRun(model: "haiku", effort: "low", budget: 0.05, answer: ["topic"], readsFiles: true)
        run.restrictions = Restrictions(
            claudeFolder: URL(filePath: "/nowhere"), codebase: "/nowhere", startedIn: "/nowhere", home: nil)
        let settings = JSONObject(parsing: Data(try #require(value(of: "--settings", in: run)).utf8))
        #expect(settings?.object("permissions")?.strings("deny") == run.restrictions.rules)
        #expect(!run.restrictions.rules.isEmpty)
    }

    @Test("It works at its own level, whatever the environment sets for everything, and answers in the form asked for")
    func form() throws {
        let run = BackgroundRun(model: "sonnet", effort: "medium", budget: 1, answer: ["id", "why"])
        let settings = JSONObject(parsing: Data(try #require(value(of: "--settings", in: run)).utf8))
        #expect(settings?.object("env")?.string("CLAUDE_CODE_EFFORT_LEVEL") == "medium")
        let schema = JSONObject(parsing: Data(try #require(value(of: "--json-schema", in: run)).utf8))
        #expect(schema?.object("properties")?.keys == ["id", "why"])
        #expect(schema?.object("properties")?.object("id")?.string("type") == "string")
        #expect(schema?.strings("required") == ["id", "why"])
    }
}

struct BackgroundAnswerTests {
    @Test("Says what it cost, also when it came to nothing")
    func answers() {
        let answer = BackgroundAnswer(json: Data(#"{"total_cost_usd": 0.1, "structured_output": {"a": "b"}}"#.utf8))
        #expect(answer?.texts?.string("a") == "b")
        #expect(answer?.cost == 0.1)
        let failed = BackgroundAnswer(json: Data(#"{"is_error": true, "total_cost_usd": 0.5}"#.utf8))
        #expect(failed?.texts == nil && failed?.cost == 0.5)
        #expect(BackgroundAnswer(json: Data("Not signed in".utf8)) == nil)
    }
}
