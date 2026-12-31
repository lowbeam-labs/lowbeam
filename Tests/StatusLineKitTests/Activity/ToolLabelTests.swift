import Foundation
import Testing

@testable import StatusLineKit

struct ToolLabelTests {
    @Test(
        "A tool is described by what it is used for",
        arguments: zip(
            [
                ("Bash", #"{"command": "swift test --token=secret", "description": "Run the\n unit tests"}"#),
                ("Bash", #"{"command": "swift test --token=secret"}"#),
                ("Edit", #"{"file_path": "/a/b c/View.swift"}"#),
                ("NotebookEdit", #"{"notebook_path": "/a/x.ipynb"}"#), ("Write", #"{"file_path": "/a/new.md"}"#),
                ("Read", "{}"),
                ("Grep", #"{"pattern": "func \\w+"}"#), ("WebSearch", #"{"query": "swift 6"}"#),
                ("WebFetch", #"{"url": "https://swift.org/blog?key=1"}"#), ("WebFetch", #"{"url": "://"}"#),
                ("Agent", #"{"description": "Review the cache"}"#), ("Agent", "{}"),
                ("Skill", #"{"skill": "swiftui"}"#), ("mcp__claude_in_chrome__click", "{}"), ("mcp__", "{}"),
                ("Monitor", #"{"description": "errors in the log"}"#), ("Monitor", "{}"), ("Unheard", "{}"),
            ],
            [
                "Run the unit tests", "running a command", "editing View.swift", "editing x.ipynb", "writing new.md",
                "reading a file", #"searching for func \w+"#, "searching the web for swift 6", "reading swift.org",
                "reading a web page", "running an agent: Review the cache", "running an agent",
                "using the skill swiftui", "using claude in chrome", "using mcp__", "watching errors in the log",
                "watching something in the background", "using Unheard",
            ]))
    func labels(tool: (name: String, input: String), expected: String) throws {
        let input = try #require(JSONObject(parsing: Data(tool.input.utf8)))
        #expect(ToolLabel.text(for: tool.name, input) == expected)
    }

    @Test func aQuestionIsRecognizedByItsLabel() {
        #expect(["AskUserQuestion", "ExitPlanMode"].allSatisfy { ToolLabel.text(for: $0, nil) == ToolLabel.question })
    }
}
