import Foundation

/// What Claude Code tells a hook about a session: https://code.claude.com/docs/en/hooks
struct HookEvent: Equatable {
    enum Kind: String, CaseIterable {
        case sessionStart = "SessionStart"
        case subagentStart = "SubagentStart"
        case subagentStop = "SubagentStop"
        /// The end of a turn.
        case stop = "Stop"
        /// The end of a turn because of an error.
        case stopFailure = "StopFailure"
        case postCompact = "PostCompact"
        case taskCreated = "TaskCreated"
        case taskCompleted = "TaskCompleted"
    }

    /// What goes on in the background.
    struct Background: Equatable {
        /// The IDs of the subagents at work.
        var agents: Set<String> = []
        /// Whether there are teammates. The list has them whether or not they are at work, and it calls them something
        /// else than all other events do.
        var hasTeammates = false
        var others: [BackgroundTask] = []
    }

    var kind: Kind
    var session: String
    /// Where the session was working, and the path of the file with its conversation.
    var directory: String?
    var transcript: String?
    /// The ID of the subagent that it is about, or in which it has happened.
    var agent: String?
    /// Whether that is one of Claude Code's own helpers, which end without a start and have no type.
    var isHelper: Bool
    /// How a session has started, such as "startup" or "resume".
    var source: String?
    /// What kind of error has ended a turn.
    var error: String?
    /// The ID of a step on the task list of the session.
    var task: String?
    /// Nil when it does not say.
    var background: Background?
    /// When Claude goes on by itself.
    var schedules: [Schedule]

    /// Nil for anything else.
    init?(json: Data) {
        guard let root = JSONObject(parsing: json), let session = root.string("session_id"),
            let kind = root.string("hook_event_name").flatMap(Kind.init)
        else { return nil }
        self.kind = kind
        self.session = session
        directory = root.string("cwd")
        transcript = root.string("transcript_path")
        agent = root.string("agent_id")
        isHelper = root.string("agent_type") == ""
        source = root.string("source")
        error = root.string("error")
        task = root.string("task_id")
        schedules = root.objects("session_crons").map {
            Schedule(
                id: $0.string("id"), expression: $0.string("schedule") ?? "",
                isRecurring: $0.bool("recurring") ?? false)
        }
        background = root.list("background_tasks")?.reduce(into: Background()) { all, task in
            switch task.string("type") {
            case "subagent": task.string("id").map { _ = all.agents.insert($0) }
            case "teammate": all.hasTeammates = true
            case let type:
                let label = task.text("description") ?? task.text("name") ?? "something in the background"
                all.others.append(BackgroundTask(id: task.string("id"), label: label, isCommand: type == "shell"))
            }
        }
    }
}
