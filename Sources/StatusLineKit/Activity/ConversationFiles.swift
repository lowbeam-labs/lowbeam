/// The files that Claude Code keeps of a session: one with the conversation and, in a folder of the same name, one for
/// each subagent, see https://code.claude.com/docs/en/hooks#subagentstop-input
struct ConversationFiles {
    private static let prefix = "agent-"
    private static let suffix = ".jsonl"

    let main: String

    private var folder: String { String(main.dropLast(Self.suffix.count)) + "/subagents" }

    /// Nil for an ID that would lead somewhere else.
    func file(ofAgent id: String) -> String? {
        id.contains("/") ? nil : "\(folder)/\(Self.prefix)\(id)\(Self.suffix)"
    }

    /// The IDs of all agents there have been.
    var agents: Set<String> {
        var agents: Set<String> = []
        FolderNames.contain(in: folder) { name in
            if name.hasPrefix(Self.prefix), name.hasSuffix(Self.suffix) {
                agents.insert(String(name.dropFirst(Self.prefix.count).dropLast(Self.suffix.count)))
            }
            return false
        }
        return agents
    }
}
