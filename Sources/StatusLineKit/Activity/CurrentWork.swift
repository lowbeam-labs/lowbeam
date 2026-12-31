/// What is going on in a session at the moment. All times are in seconds since 1970.
enum CurrentWork: Equatable {
    /// The last of the tools that are at work, and how many others there are.
    case tool(String, others: Int, since: Double)
    case thinking(since: Double)
    /// The turn is over, and Claude goes on when its agents are done.
    case agents(since: Double)
    /// The turn is over, but something else still runs in the background. If it ends, Claude goes on.
    case background(String, others: Int, since: Double)
    /// The turn is over, and Claude goes on by itself at a certain time.
    case scheduled(since: Double)
    /// Claude has stopped, and goes on by itself when a usage limit has reset, for example.
    case paused(Pause.Reason, since: Double)
    /// Claude has asked something, and goes on with the answer.
    case question(since: Double)
    /// The next word is the user's.
    case waiting(since: Double)

    /// Whether Claude or one of its agents does something.
    var isActive: Bool {
        switch self {
        case .tool, .thinking, .agents: true
        case .background, .scheduled, .paused, .question, .waiting: false
        }
    }
}
