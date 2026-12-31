import Foundation

/// What a part of a conversation file says about the work in it. The file has one JSON object on each line.
struct ConversationLines {
    /// What happens, in its order. All times are in seconds since 1970.
    enum Moment {
        /// The user has asked for something.
        case prompt(time: Double)
        /// A tool has answered, or Claude Code has added something itself.
        case input(time: Double, toolUse: String?)
        /// Something in the background has news. It is known by the IDs under which it was launched.
        case report(of: [String], time: Double)
        case answer(Answer)
        case toolUse(id: String, label: String, time: Double)
        /// The turn is over, with so many agents still at work.
        case end(Request.Ending, time: Double, agents: Int)
        case compaction(time: Double)
        /// Something goes on in the background under this ID: a command, an agent, somebody who watches a file. It is
        /// the same when an agent is given something else to do.
        case launch(String, isCommand: Bool, time: Double)
        /// It has come to its end, or somebody has ended it.
        case landing(String, isWhole: Bool, time: Double)
        /// A teammate has done what it was given, and waits for more. It is known by its name.
        case rest(String)
        /// A Stop hook has sent Claude on with what was over already.
        case resumption(time: Double)
        /// Claude Code waits before it goes on by itself, and says itself what for and until when.
        case pause(Pause.Reason, until: String, time: Double)
        /// It does not go on by itself anymore.
        case pauseCalledOff
        /// Something was refused because a usage limit is reached.
        case refusal(time: Double)
        /// The limit has reset, and Claude Code goes on with what it has stopped.
        case continuation(time: Double)
        /// Claude is going to go on by itself under this ID, as with /loop, and for the first time then.
        case schedule(String, first: Double)
        /// It is time for that. What it begins with can wait for others, or be sent along with something else.
        case due(String, time: Double)
        /// It does so now.
        case round(of: String, time: Double)
        /// It does not do so anymore.
        case unscheduling(String)
        /// A step on Claude's list is still to be done, or is again.
        case opening(step: String, time: Double)
        /// Claude has taken a step off its list.
        case dropping(step: String, time: Double)
        /// The Mac was asleep, and everything on it. No line tells of that.
        case nap(from: Double, until: Double)

        /// Nil where nobody says when it was.
        var time: Double? {
            switch self {
            case .prompt(let time), .input(let time, _), .report(_, let time), .toolUse(_, _, let time),
                .end(_, let time, _), .compaction(let time), .launch(_, _, let time), .landing(_, _, let time),
                .resumption(let time), .pause(_, _, let time), .refusal(let time), .continuation(let time),
                .due(_, let time), .round(_, let time), .opening(_, let time), .dropping(_, let time),
                .nap(let time, _):
                time
            case .answer(let answer): answer.time
            case .rest, .pauseCalledOff, .schedule, .unscheduling: nil
            }
        }
    }

    /// One answer of a model. It is in the file once for each of its parts.
    struct Answer: Codable, Equatable {
        var id: String
        var time: Double
        /// Everything that went through the model for it, also what it had in its cache.
        var tokens: Int
        /// How much of that was the context.
        var context: Int
        /// Whether the turn is over with it.
        var isLast: Bool
    }

    private(set) var moments: [Moment] = []
    private(set) var totals = ConversationTotals()
    /// What Claude has said to the user.
    private(set) var texts: [(time: Double, text: String)] = []

    init(_ lines: Data) {
        RawLine.forEach(in: lines) { read($0) }
    }

    /// When a conversation has begun, by the first line of its file that says when it was written. Nil when the first
    /// megabyte does not say.
    static func beginning(of file: String) -> Double? {
        guard let start = try? FileHandle(readingFile: file)?.read(upToCount: 1 << 20) else { return nil }
        return start.withUnsafeBytes { RawLine(bytes: $0).text(after: #""timestamp":""#).flatMap(seconds) }
    }

    private mutating func read(_ line: RawLine) {
        // What was sent while Claude was working is in lines of another kind, and so is what the background reports.
        if line.contains("<task-notification>") { readNotifications(in: line) }
        if line.contains(#""type":"assistant""#) {
            JSONObject(parsing: line.data).map { readAnswer($0) }
        } else if line.contains(#""type":"system""#) {
            JSONObject(parsing: line.data).map { readSystem($0) }
        } else if line.contains(#""type":"user""#) {
            readUser(line)
        } else if line.contains(#""type":"session_cron_carry""#) {
            // Whoever leaves a session can end its schedules, too.
            let ended = JSONObject(parsing: line.data)?.object("attachment")?.strings("ended") ?? []
            moments += ended.map(Moment.unscheduling)
        }
    }

    private mutating func readAnswer(_ entry: JSONObject) {
        guard entry.string("type") == "assistant", let message = entry.object("message"),
            let time = Self.time(of: entry)
        else { return }
        if let id = message.string("id"), let usage = message.object("usage") {
            let fields = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
            let context = fields.reduce(0) { $0 + (usage.count($1) ?? 0) }
            // What Claude Code says itself, for example about an error, has used nothing.
            if context > 0 {
                let tokens = context + (usage.count("output_tokens") ?? 0)
                let isLast = message.string("stop_reason") == "end_turn"
                moments.append(
                    .answer(Answer(id: id, time: time, tokens: tokens, context: context, isLast: isLast)))
            }
        }
        for block in message.objects("content") {
            switch block.string("type") {
            case "text": block.string("text").map { texts.append((time, $0)) }
            case "tool_use": readToolUse(block, at: time)
            default: break
            }
        }
        guard entry.bool("isApiErrorMessage") == true else { return }
        if entry.string("error") == "rate_limit" { moments.append(.refusal(time: time)) }
        moments.append(.end(.stopped, time: time, agents: 0))
    }

    private mutating func readToolUse(_ block: JSONObject, at time: Double) {
        guard let tool = block.text("name") else { return }
        let input = block.object("input")
        totals.tools[tool, default: 0] += 1
        if tool == "Skill", let skill = input?.text("skill") { totals.skills[skill, default: 0] += 1 }
        if let id = block.string("id") {
            moments.append(.toolUse(id: id, label: ToolLabel.text(for: tool, input), time: time))
        }
        switch tool {
        case "SendMessage": input?.string("to").map { moments.append(.launch($0, isCommand: false, time: time)) }
        case "TaskUpdate":
            guard let step = input?.string("taskId") else { return }
            switch input?.string("status") {
            case "pending", "in_progress": moments.append(.opening(step: step, time: time))
            case "deleted": moments.append(.dropping(step: step, time: time))
            // A hook tells of the end of a step.
            default: break
            }
        default: break
        }
    }

    private mutating func readSystem(_ entry: JSONObject) {
        guard entry.string("type") == "system", let time = Self.time(of: entry) else { return }
        switch entry.string("subtype") {
        case "compact_boundary":
            totals.compactions += 1
            moments.append(.compaction(time: time))
        case "turn_duration":
            let agents = entry.count("pendingBackgroundAgentCount") ?? 0
            moments.append(.end(.completed, time: time, agents: agents))
        case "scheduled_task_fire":
            entry.string("taskId").map { moments.append(.due($0, time: time)) }
        case "informational": entry.string("content").map { readNotice($0, at: time) }
        default: break
        }
    }

    /// What Claude Code says about going on by itself, in a notice or as the answer to /rate-limit-options.
    private mutating func readNotice(_ text: String, at time: Double) {
        if let end = text.range(of: "continue automatically at ")?.upperBound {
            moments.append(.pause(.limit, until: String(text[end...].prefix { $0 != "." }), time: time))
        } else if text.hasPrefix("Goal still active "), let end = text.range(of: "retrying in ")?.upperBound {
            let end = text[end...].prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
            moments.append(.pause(.retry, until: end, time: time))
        } else if text.hasPrefix("Automatic continue ") {
            moments.append(.pauseCalledOff)
        }
    }

    /// What gives Claude nothing to do: commands of Claude Code itself, what they have printed, what it tells Claude
    /// besides, shell commands of the user, and what is left of the conversation after a compaction. If something comes
    /// of one of them, the answer shows it.
    private static let asides: [StaticString] = [
        #""content":"<command-name>"#, #""content":"<local-command-"#, #""content":"<system-reminder>"#,
        #""content":"<bash-"#, #""isCompactSummary":true"#,
    ]

    /// What a command of Claude Code itself has printed.
    private static let output: StaticString = #""content":"<local-command-stdout>"#

    /// What comes from somebody who works for this session: something in the background, an agent or a teammate.
    /// Another session of the user can have a message, too, but that asks for something of its own.
    private static let reports: [StaticString] = [
        #""content":"<task-notification>"#,
        #""content":"Another Claude session sent a message:\n<teammate-message "#,
        #""content":"Another Claude session sent a message:\n<agent-message "#,
    ]

    /// What a tool has printed can be long, and only its ID counts. So these lines are not taken apart.
    private mutating func readUser(_ line: RawLine) {
        guard let time = line.text(after: #""timestamp":""#).flatMap(Self.seconds) else { return }
        if let toolUse = line.text(after: #""tool_use_id":""#) {
            moments.append(.input(time: time, toolUse: toolUse))
            if let command = line.text(after: #""backgroundTaskId":""#) {
                moments.append(.launch(command, isCommand: true, time: time))
            } else if let other = Self.launch(in: line) {
                moments.append(.launch(other, isCommand: false, time: time))
            } else if line.contains(#""nextFireAt":"#) || line.contains(#""task_id":""#) {
                JSONObject(parsing: line.data)?.object("toolUseResult").map { readResult($0, at: time) }
            }
        } else if line.contains(#""queueTranscriptOnly":true"#) {
            // Nothing begins with it: while a usage limit is reached, what comes in is only written down.
            return
        } else if line.contains(#""text":"[Request interrupted by user"#) {
            moments.append(.end(.interrupted, time: time, agents: 0))
        } else if let output = line.text(after: Self.output, until: "</local-command-stdout>") {
            readNotice(output, at: time)
        } else if Self.reports.contains(where: line.contains) {
            readReport(line, at: time)
        } else if !Self.asides.contains(where: line.contains) {
            let isTyped = !line.contains(#""isMeta":true"#)
            if let schedule = line.text(after: #""scheduledTaskId":""#) {
                moments.append(.round(of: schedule, time: time))
            } else if line.contains(#""content":"Stop hook feedback:"#) {
                moments.append(.resumption(time: time))
            } else if line.contains(#""kind":"auto-continuation""#) {
                moments.append(.continuation(time: time))
            } else {
                moments.append(isTyped ? .prompt(time: time) : .input(time: time, toolUse: nil))
            }
            if isTyped, line.contains(#""content":"<command-message>"#) { readSkill(in: line) }
        }
    }

    /// Claude has just made a schedule, and Claude Code says when it begins, in milliseconds since 1970. Or Claude has
    /// stopped something, which nobody tells of later.
    private mutating func readResult(_ result: JSONObject, at time: Double) {
        if let schedule = result.string("id"), let first = result.number("nextFireAt") {
            moments.append(.schedule(schedule, first: first / 1000))
        } else if let task = result.string("task_id") {
            moments.append(.landing(task, isWhole: false, time: time))
        }
    }

    /// The ID by which something that is no command reports later. Nil when nothing was left to itself.
    private static func launch(in line: RawLine) -> String? {
        if line.contains(#""status":"async_launched""#) {
            return line.text(after: #""agentId":""#) ?? line.text(after: #""taskId":""#)
        }
        if line.contains(#""status":"teammate_spawned""#) {
            return line.text(after: #""teammate_id":""#)?.split(separator: "@").first.map(String.init)
        }
        // Somebody who watches something.
        return line.text(after: #""toolUseResult":{"taskId":""#)
    }

    /// It can come from several at the same time.
    private mutating func readReport(_ line: RawLine, at time: Double) {
        let tasks = line.parts(from: "<task-id>").compactMap { $0.text(after: "<task-id>", until: "</task-id>") }
        let marks: [StaticString] = [#"<teammate-message teammate_id=\""#, #"<agent-message from=\""#]
        let messages = marks.flatMap { mark in
            line.parts(from: mark).compactMap { part in
                part.text(after: mark, until: #"\""#).map { (sender: $0, part: part) }
            }
        }
        for (sender, part) in messages where part.contains(#">\n{\"type\":\"idle_notification\""#) {
            moments.append(.rest(sender))
        }
        moments.append(.report(of: tasks + messages.map(\.sender), time: time))
    }

    /// One that the user has typed. Those that Claude uses itself are tools.
    private mutating func readSkill(in line: RawLine) {
        guard let name = line.text(after: "<command-name>/")?.prefixMatch(of: /[\w:.-]+/) else { return }
        totals.skills[String(name.output), default: 0] += 1
    }

    /// Each says which run in the background is over, and how that went.
    private mutating func readNotifications(in line: RawLine) {
        let time = line.text(after: #""timestamp":""#).flatMap(Self.seconds)
        for report in line.parts(from: "<task-id>") {
            // Somebody can also write about such reports.
            guard let task = report.text(after: "<task-id>", until: "</task-id>"), !task.isEmpty,
                task.allSatisfy({ $0.isLetter || $0.isNumber || "._-".contains($0) })
            else { continue }
            let status = report.text(after: "<status>", until: "</status>") ?? ""
            let isWhole = ["completed", "failed"].contains(status)
            guard isWhole || ["killed", "stopped"].contains(status) else { continue }
            totals.hasFailed[task] = status != "completed"
            if let time { moments.append(.landing(task, isWhole: isWhole, time: time)) }
        }
    }

    private static func time(of entry: JSONObject) -> Double? { entry.string("timestamp").flatMap(seconds) }

    private static func seconds(_ text: String) -> Double? {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return ((try? style.parse(text)) ?? (try? Date(text, strategy: .iso8601)))?.timeIntervalSince1970
    }
}
