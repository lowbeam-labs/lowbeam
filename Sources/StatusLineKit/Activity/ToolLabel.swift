import Foundation

/// Says in a few words what Claude does with a tool.
enum ToolLabel {
    /// For the tools that put a question to the user.
    static let question = "waiting for your answer"

    static func text(for tool: String, _ input: JSONObject?) -> String {
        let field = { (key: String) in input?.text(key)?.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let file = (field("file_path") ?? field("notebook_path")).map { URL(filePath: $0).lastPathComponent }
        return switch tool {
        // The command itself can hold a password, and would say little.
        case "Bash", "PowerShell": field("description") ?? "running a command"
        case "Edit", "MultiEdit", "NotebookEdit": "editing \(file ?? "a file")"
        case "Write": "writing \(file ?? "a file")"
        case "Read": "reading \(file ?? "a file")"
        case "Grep", "Glob": "searching for \(field("pattern") ?? "something")"
        case "WebSearch": "searching the web for \(field("query") ?? "something")"
        case "WebFetch": "reading \(field("url").flatMap { URL(string: $0)?.host() } ?? "a web page")"
        case "Agent", "Task": "running an agent" + (field("description").map { ": \($0)" } ?? "")
        case "Skill": "using the skill \(field("skill") ?? "that fits")"
        case "AskUserQuestion", "ExitPlanMode": question
        case "EnterPlanMode", "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet": "updating the plan"
        case "ListAgents": "looking at its agents"
        case "SendMessage": "talking to an agent"
        case "Monitor": "watching " + (field("description") ?? "something in the background")
        case "TaskStop": "stopping something in the background"
        case "ScheduleWakeup", "CronCreate", "CronDelete", "CronList": "planning the next round"
        case "ToolSearch": "looking for a tool"
        case "PushNotification": "sending you a notification"
        case "LSP": "looking through the code"
        case "EnterWorktree", "ExitWorktree": "changing the worktree"
        case "Artifact": "publishing a page"
        case "Workflow": "running a workflow"
        default: tool.hasPrefix("mcp__") ? "using \(server(of: tool))" : "using \(tool)"
        }
    }

    /// The tools of a server are called mcp__server__tool.
    private static func server(of tool: String) -> String {
        let parts = tool.split(separator: "__")
        return parts.count > 1 ? String(parts[1].replacing("_", with: " ")) : tool
    }
}
