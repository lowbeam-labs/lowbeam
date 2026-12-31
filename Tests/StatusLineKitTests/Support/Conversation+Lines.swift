import Foundation

@testable import StatusLineKit

/// Lines as Claude Code writes them into the file of a conversation, some seconds after the start.
enum Talk {
    /// In the past: what is written into a cache now is never too old for it.
    static let start = 1_700_000_000.0

    static func prompt(_ text: String, at time: Double) -> String {
        #"{"isSidechain":false,"type":"user","message":{"role":"user","content":"\#(text)"},"timestamp":"\#(stamp(time))"}"#
    }

    /// One part of an answer. All parts have the same ID and the same numbers.
    static func answer(
        _ id: String, _ block: String = "{}", at time: Double, context: Int = 1000, stop: String = "tool_use"
    ) -> String {
        let usage =
            #"{"input_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":\#(context - 5),"output_tokens":10}"#
        return
            #"{"isSidechain":false,"message":{"id":"\#(id)","role":"assistant","content":[\#(block)],"stop_reason":"\#(stop)","#
            + #""usage":\#(usage)},"type":"assistant","timestamp":"\#(stamp(time))"}"#
    }

    static func text(_ text: String) -> String { #"{"type":"text","text":"\#(text)"}"# }

    static func use(_ tool: String, _ id: String, _ input: String = "{}") -> String {
        #"{"type":"tool_use","id":"\#(id)","name":"\#(tool)","input":\#(input)}"#
    }

    static func result(of id: String, _ content: String = "done", at time: Double) -> String {
        #"{"isSidechain":false,"type":"user","message":{"role":"user","content":[{"tool_use_id":"\#(id)","type":"tool_result","#
            + #""content":"\#(content)"}]},"timestamp":"\#(stamp(time))"}"#
    }

    /// What Claude Code notes when a turn is over, unless there are teammates or somebody has turned that off.
    static func turn(agents: Int = 0, at time: Double) -> String {
        let pending = agents == 0 ? "" : #""pendingBackgroundAgentCount":\#(agents),"#
        return #"{"isSidechain":false,"type":"system","subtype":"turn_duration","durationMs":5000,\#(pending)"#
            + #""timestamp":"\#(stamp(time))"}"#
    }

    static func compaction(at time: Double) -> String {
        #"{"isSidechain":false,"type":"system","subtype":"compact_boundary","timestamp":"\#(stamp(time))"}"#
    }

    static func notification(_ tasks: [(id: String, status: String)], at time: Double) -> String {
        let parts = tasks.map {
            #"<task-notification>\n<task-id>\#($0.id)</task-id>\n<status>\#($0.status)</status>\n</task-notification>"#
        }
        return prompt(parts.joined(separator: #"\n"#), at: time)
    }

    static func interruption(at time: Double) -> String {
        prompt("", at: time).replacing(
            #""content":"""#, with: #""content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]"#)
    }

    /// What several teammates say to the session at the same time, each by its name. Without words, one has nothing
    /// left to do.
    static func messages(_ messages: [(name: String, words: String?)], at time: Double) -> String {
        let blocks = messages.map { name, words in
            let note = #"{\"type\":\"idle_notification\",\"from\":\"\#(name)\",\"idleReason\":\"available\"}"#
            let content = words ?? note
            return #"<teammate-message teammate_id=\"\#(name)\" color=\"green\">\n\#(content)\n</teammate-message>"#
        }
        return prompt(#"Another Claude session sent a message:\n"# + blocks.joined(separator: #"\n\n"#), at: time)
    }

    /// The answer of the tool that leaves a command to itself.
    static func launch(_ command: String, at time: Double) -> String {
        with(#""toolUseResult":{"backgroundTaskId":"\#(command)"}"#, in: result(of: "t", at: time))
    }

    /// The answer of the tool that stops something in the background. Nothing else tells of its end.
    static func stop(_ task: String, at time: Double) -> String {
        with(
            #""toolUseResult":{"message":"Stopped","task_id":"\#(task)","task_type":"local_bash","command":"x"}"#,
            in: result(of: "t", at: time))
    }

    /// The answer of the tool that makes a schedule, whose first round is so many seconds after the start.
    static func schedule(_ id: String, first: Double, at time: Double) -> String {
        with(
            #""toolUseResult":{"id":"\#(id)","recurring":true,"nextFireAt":\#((start + first) * 1000),"maxAgeMs":2592000000}"#,
            in: result(of: "t", at: time))
    }

    /// What Claude Code notes when it is time for a round.
    static func due(_ schedule: String, at time: Double) -> String {
        #"{"isSidechain":false,"type":"system","subtype":"scheduled_task_fire","taskId":"\#(schedule)","#
            + #""cron":"*/5 * * * *","timestamp":"\#(stamp(time))"}"#
    }

    static func round(of schedule: String, _ text: String = "Look", at time: Double) -> String {
        with(#""isMeta":true,"scheduledTaskId":"\#(schedule)""#, in: prompt(text, at: time))
    }

    /// A round that begins with a skill is written as if somebody had typed that.
    static func round(of schedule: String, skill: String, at time: Double) -> String {
        let text = #"<command-message>\#(skill)</command-message>\n<command-name>/\#(skill)</command-name>"#
        return with(#""scheduledTaskId":"\#(schedule)""#, in: prompt(text, at: time))
    }

    /// What is written when somebody leaves a session and ends its schedules.
    static func unscheduling(_ ids: [String]) -> String {
        #"{"isSidechain":false,"attachment":{"type":"session_cron_carry","tasks":[],"ended":\#(ids)},"type":"attachment"}"#
    }

    /// A Stop hook does not let Claude stop.
    static func feedback(at time: Double) -> String {
        with(#""isMeta":true"#, in: prompt(#"Stop hook feedback:\nThe tests fail."#, at: time))
    }

    /// What Claude Code tells the user itself.
    static func notice(_ text: String, at time: Double) -> String {
        #"{"isSidechain":false,"type":"system","subtype":"informational","content":"\#(text)","level":"notice","#
            + #""timestamp":"\#(stamp(time))"}"#
    }

    /// What Claude Code says when it waits for a usage limit. 23:00 is 2800 seconds after the start.
    static func wait(until end: String = "11pm", at time: Double) -> String {
        notice("Usage limit reached · set to continue automatically at \(end)", at: time)
    }

    /// An error of the API is written as an answer that has used nothing.
    static func refusal(_ error: String = "rate_limit", at time: Double) -> String {
        with(#""isApiErrorMessage":true,"error":"\#(error)""#, in: answer("e\(time)", at: time, stop: "stop_sequence"))
            .replacing(#""input_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":995"#, with: "")
            .replacing(#"{,"output_tokens":10}"#, with: #"{"output_tokens":0}"#)
    }

    /// What Claude Code says when an error came in the way of a goal.
    static func retry(in end: String = "1 min", at time: Double) -> String {
        notice("Goal still active · the API was unavailable · retrying in \(end) (1/3) · send a message", at: time)
    }

    /// The next try for a goal.
    static func checkIn(at time: Double) -> String {
        prompt(#"<task-notification>\n<summary>Goal check-in: continuing</summary>\n</task-notification>"#, at: time)
    }

    /// The limit has reset, and Claude Code goes on by itself.
    static func continuation(at time: Double) -> String {
        with(#""isMeta":true,"origin":{"kind":"auto-continuation"}"#, in: prompt("Your limit has reset.", at: time))
    }

    /// What Claude Code notes at once when something comes in. Claude hears of it later.
    static func queued(_ line: String) -> String {
        line.replacing(#""type":"user""#, with: #""type":"queue-operation","operation":"enqueue""#)
    }

    /// Something that comes in while a usage limit is reached is only written down.
    static func filed(_ line: String) -> String { with(#""queueTranscriptOnly":true"#, in: line) }

    private static func with(_ fields: String, in line: String) -> String { line.dropLast() + "," + fields + "}" }

    private static func stamp(_ time: Double) -> String {
        Date(timeIntervalSince1970: start + time).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static func data(_ lines: [String]) -> Data { Data(lines.map { $0 + "\n" }.joined().utf8) }
}
