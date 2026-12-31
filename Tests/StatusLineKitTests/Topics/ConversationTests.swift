import Foundation
import Testing

@testable import StatusLineKit

struct ConversationTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
    }

    private func messages(_ lines: [String]) throws -> [String] {
        let file = temporary.url.appending(path: "conversation.jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: file)
        return Conversation(endOf: file).messages
    }

    private func user(_ text: String) -> String {
        #"{"type": "user", "promptSource": "typed", "message": {"role": "user", "content": "\#(text)"}}"#
    }

    @Test("Reads what the user and Claude have said, also while Claude was working")
    func whatIsSaid() throws {
        let messages = try messages([
            user("add a map"),
            #"{"type": "assistant", "message": {"content": [{"type": "text", "text": "I'll look\n at it."}]}}"#,
            #"{"type": "attachment", "attachment": {"type": "queued_command", "prompt": "with rain"}}"#,
            """
            {"type": "attachment", "attachment": {"type": "queued_command", "prompt": [
            """.trimmingCharacters(in: .newlines)
                + #"{"type": "text", "text": "and wind"}, {"type": "image", "source": {}}]}}"#,
        ])
        #expect(messages == ["User: add a map", "Claude: I'll look at it.", "User: with rain", "User: and wind"])
    }

    @Test(
        "Everything else in the file is passed over",
        arguments: [
            #"{"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash", "input": {}}]}}"#,
            #"{"type": "assistant", "message": {"content": [{"type": "thinking", "thinking": "hm"}]}}"#,
            #"{"type": "user", "message": {"content": [{"type": "tool_result", "content": "a long text"}]}}"#,
            #"{"type": "user", "message": {"content": [{"type": "document", "text": "a file"}]}}"#,
            #"{"type": "user", "isMeta": true, "message": {"content": "a note"}}"#,
            #"{"type": "user", "isCompactSummary": true, "message": {"content": "a summary"}}"#,
            #"{"type": "assistant", "isSidechain": true, "message": {"content": [{"type": "text", "text": "a"}]}}"#,
            #"{"type": "user", "message": {"content": "<task-notification>done</task-notification>"}}"#,
            #"{"type": "user", "message": {"content": "Another Claude session sent a message:\n<teammate-message>"}}"#,
            #"{"type": "attachment", "attachment": {"type": "file", "prompt": "no"}}"#,
            #"{"type": "queue-operation", "content": "add a map"}"#, #"{"type": "user", "message": {"content": " "}}"#,
            #"{"type": "user", "message": {"content": "cut in the mid"#, "", "[]",
        ])
    func otherEntries(line: String) throws {
        #expect(try messages([user("before"), line, user("after")]) == ["User: before", "User: after"])
    }

    @Test("The last 25 count, however much tools have printed between them, and only the beginning of a long one")
    func length() throws {
        let output =
            #"{"type": "user", "message": {"content": [{"type": "tool_result", "content": "\#(String(repeating: "x", count: 100_000))"}]}}"#
        let messages = try messages((1...40).flatMap { [user("number \($0)"), output] })
        #expect(messages.count == 25)
        #expect(messages.first == "User: number 16")
        #expect(messages.last == "User: number 40")
        #expect(try self.messages([user(String(repeating: "y", count: 5000))]).first?.count == 606)
    }

    @Test("It has begun with the first message, and not with the commands before it")
    func beginning() throws {
        let file = temporary.url.appending(path: "conversation.jsonl")
        #expect(!Conversation.hasBegun(in: file))
        let command = user("<command-name>/effort</command-name>")
        #expect(try messages([command]).isEmpty)
        #expect(!Conversation.hasBegun(in: file))
        #expect(try messages([command, user("a rain map")]).count == 1)
        #expect(Conversation.hasBegun(in: file))
    }
}
