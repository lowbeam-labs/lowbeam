import Foundation
import Testing

@testable import StatusLineKit

struct TopicFinderTests {
    /// Stands in for Claude Code: gives a prepared answer and remembers what it was given, and what was paid.
    private final class FakeClaude {
        var output = ""
        var commands: [Command] = []
        var inputs: [String] = []
        var costs: [Double] = []
    }

    private let claude = FakeClaude()
    private let temporary: TemporaryFolder
    private let finder: TopicFinder

    init() throws {
        temporary = try TemporaryFolder()
        finder = TopicFinder(
            model: "haiku",
            run: { [claude] run, input in
                claude.commands.append(run.command(program: ""))
                claude.inputs.append(input)
                return .finished(succeeded: true, output: Array(claude.output.utf8))
            },
            recordCost: { [claude] in claude.costs.append($0) },
            desk: TopicDesk(cache: Cache(folder: temporary.url.appending(path: "cache")), ask: { _ in }))
        try Data(#"{"type": "user", "message": {"content": "add a map with rain"}}"#.utf8).write(to: file)
    }

    private var file: URL { temporary.url.appending(path: "conversation.jsonl") }
    private var subject: Subject? { finder.desk.subject(of: .init(session: "a"), now: .now) }

    @Test(
        "The topic is one short line of plain text",
        arguments: zip(
            [
                #"Rain map"#, #" Rain\n map "#, #"Rain\u001b[31m map"#,
                "Rain map for the weather app with wind and warnings",
            ],
            ["Rain map", "Rain map", "Rain[31m map", "Rain map for the weather app with wind and…"]))
    func topic(answer: String, expected: String) {
        claude.output = #"{"total_cost_usd": 0.004, "structured_output": {"topic": "\#(answer)"}}"#
        finder.find(.init(session: "a", transcript: file.path))
        #expect(subject == Subject(topic: expected))
        #expect(claude.costs == [0.004])
    }

    @Test(
        "How far the work is only counts when Claude has said it in these words",
        arguments: zip(
            ["7 of 12 findings", "7 of  12\\n findings", "8 of 12 findings", "", "most of it"],
            [12, 12, nil, nil, nil]))
    func goal(quote: String, expected: Int?) throws {
        let line =
            #"{"type": "assistant", "message": {"content": [{"type": "text", "text": "**7 of 12 findings** are fixed"}]}}"#
        try Data(line.utf8).write(to: file)
        claude.output = """
            {"structured_output": {"topic": "Rain map", "progress": "\(quote)", "counted": "findings"}}
            """
        finder.find(.init(session: "a", transcript: file.path))
        #expect(subject?.topic == "Rain map")
        #expect(subject?.goal?.total == expected)
        #expect(subject?.goal.map(\.unit) == expected.map { _ in "findings" })
    }

    @Test("The run has no tools, little money, and its messages where no other user of the Mac can read them")
    func run() throws {
        finder.find(.init(session: "a", transcript: file.path))
        let command = try #require(claude.commands.first)
        #expect(command.value(of: "--tools") == "")
        #expect(command.value(of: "--max-budget-usd") == "0.05")
        #expect(command.value(of: "--model") == "haiku")
        #expect(command.value(of: "--settings")?.contains(#""CLAUDE_CODE_EFFORT_LEVEL":"low""#) == true)
        #expect(!command.arguments.contains { $0.contains("rain") })
        #expect(claude.inputs.first?.contains("\nUser: add a map with rain\n") == true)
    }

    @Test(
        "An answer without a topic leaves the last one",
        arguments: ["", #"{"total_cost_usd": 0.05}"#, #"{"structured_output": {"topic": " "}}"#])
    func noTopic(output: String) {
        finder.desk.set(Subject(topic: "Wind map"), of: "a", now: .now)
        claude.output = output
        finder.find(.init(session: "a", transcript: file.path))
        #expect(subject == Subject(topic: "Wind map"))
    }

    @Test func withoutMessagesNobodyIsAsked() {
        finder.find(.init(session: "a", transcript: "/nowhere"))
        #expect(claude.commands.isEmpty)
    }
}
