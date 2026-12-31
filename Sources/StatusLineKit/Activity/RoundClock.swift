/// What a conversation says about the times at which Claude goes on by itself, as with /loop. All of it is by the IDs
/// of the schedules, and all times are in seconds since 1970.
struct RoundClock: Codable, Equatable {
    /// When the first round was going to begin.
    private(set) var first: [String: Double] = [:]
    /// When it was time for the last one.
    private(set) var last: [String: Double] = [:]
    /// The schedules that were ended when somebody left the session.
    private(set) var ended: Set<String> = []

    mutating func follow(_ moment: ConversationLines.Moment) {
        switch moment {
        case .schedule(let id, let time): first.note(time, for: id)
        case .due(let id, let time), .round(let id, let time): last.note(time, for: id)
        case .unscheduling(let id): ended.insert(id)
        default: break
        }
    }
}
