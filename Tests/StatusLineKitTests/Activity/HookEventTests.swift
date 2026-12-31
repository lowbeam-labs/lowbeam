import Foundation
import Testing

@testable import StatusLineKit

struct HookEventTests {
    @Test("Reads the documented fields where the documentation puts them")
    func documentedFields() throws {
        let json = """
            {
              "session_id": "abc123", "transcript_path": "/a.jsonl", "cwd": "/work", "hook_event_name": "Stop",
              "stop_hook_active": true, "last_assistant_message": "Done.",
              "background_tasks": [
                {"id": "task-001", "type": "shell", "status": "running", "description": "tail logs", "command": "tail -f /x"},
                {"id": "agent-7", "type": "subagent", "status": "running", "description": "Review", "agent_type": "general"},
                {"id": "w1", "type": "workflow", "status": "running", "name": "audit"}, {"type": "monitor"},
                {"type": "subagent"}, {"id": "t1", "type": "teammate", "status": "running", "description": "Fix the map"}
              ],
              "session_crons": [{"id": "cron-001", "schedule": "0 9 * * 1-5", "recurring": true, "prompt": "check"}]
            }
            """
        let event = try #require(HookEvent(json: Data(json.utf8)))
        #expect(event.kind == .stop)
        #expect(event.session == "abc123")
        #expect((event.directory, event.transcript) == ("/work", "/a.jsonl"))
        #expect(event.agent == nil)
        #expect(event.background?.agents == ["agent-7"])
        #expect(event.background?.hasTeammates == true)
        #expect(
            event.background?.others == [
                .init(id: "task-001", label: "tail logs", isCommand: true),
                .init(id: "w1", label: "audit", isCommand: false),
                .init(id: nil, label: "something in the background", isCommand: false),
            ])
        #expect(event.schedules == [Schedule(id: "cron-001", expression: "0 9 * * 1-5", isRecurring: true)])
        #expect(!event.isHelper)
    }

    @Test(
        "Every kind says what it is about",
        arguments: zip(
            [
                #""hook_event_name": "SessionStart", "source": "resume""#,
                #""hook_event_name": "SubagentStart", "agent_id": "a1", "agent_type": "x""#,
                #""hook_event_name": "SubagentStop", "agent_id": "a1", "background_tasks": []"#,
                #""hook_event_name": "StopFailure", "error": "rate_limit""#, #""hook_event_name": "PostCompact""#,
                #""hook_event_name": "TaskCreated", "task_id": "3""#,
                #""hook_event_name": "TaskCompleted", "task_id": "3""#,
            ], ["resume", "a1", "a1 []", "rate_limit", "", "3", "3"]))
    func kinds(fields: String, expected: String) throws {
        let event = try #require(HookEvent(json: Data(#"{"session_id": "s", \#(fields)}"#.utf8)))
        let parts = [
            event.source, event.agent, event.error, event.task, event.background.map { "\($0.agents.sorted())" },
        ]
        #expect(parts.compactMap(\.self).joined(separator: " ") == expected)
    }

    @Test("Claude Code's own helpers have no type")
    func helpers() {
        let isHelper = { (fields: String) in
            HookEvent(json: Data(#"{"session_id": "s", "hook_event_name": "SubagentStop"\#(fields)}"#.utf8))?.isHelper
        }
        #expect(isHelper(#", "agent_type": """#) == true)
        #expect(isHelper(#", "agent_type": "general-purpose""#) == false)
        #expect(isHelper("") == false)
    }

    @Test(
        "Only something in the list makes Claude go on by itself, also when it does not say when",
        arguments: zip(
            [
                #"[{"id": "c"}]"#, #"[{"id": "d", "schedule": "1 2 3 4 *", "recurring": true}, 7]"#,
                #"[{"schedule": "1 2 3 4 *"}]"#, "[]", "null", "true",
            ],
            [
                [Schedule(id: "c", expression: "", isRecurring: false)],
                [.init(id: "d", expression: "1 2 3 4 *", isRecurring: true)],
                [.init(expression: "1 2 3 4 *", isRecurring: false)], [], [], [],
            ]))
    func schedules(list: String, expected: [Schedule]) {
        let json = #"{"session_id": "s", "hook_event_name": "Stop", "session_crons": \#(list)}"#
        #expect(HookEvent(json: Data(json.utf8))?.schedules == expected)
    }

    @Test("A list that is none says nothing, and that is not the same as an empty one")
    func damagedList() throws {
        let event = { (tasks: String) in
            HookEvent(
                json: Data(#"{"session_id": "s", "hook_event_name": "Stop", "background_tasks": \#(tasks)}"#.utf8))
        }
        #expect(event(#""x""#) != nil)
        #expect(event(#""x""#)?.background == nil)
        #expect(event("null")?.background == nil)
        #expect(event("[]")?.background == .init())
        #expect(event("[1, null]")?.background == .init())
    }

    @Test(
        "Anything else is no event",
        arguments: [#"{"hook_event_name": "Stop"}"#, #"{"session_id": "s", "hook_event_name": "PreToolUse"}"#])
    func others(text: String) {
        #expect(HookEvent(json: Data(text.utf8)) == nil)
    }
}
