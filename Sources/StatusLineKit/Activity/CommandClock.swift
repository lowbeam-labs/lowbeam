/// The commands that go on in the background, and since when. All times are in seconds since 1970.
struct CommandClock: Codable, Equatable {
    /// By the IDs of the commands.
    private(set) var began: [String: Double] = [:]
    /// When one of them has last ended. Nil before the first time.
    private var lastEnded: Double?

    /// Takes what has happened, and says which commands have ended by themselves and how many seconds they took.
    mutating func follow(_ moments: [ConversationLines.Moment]) -> [Completion] {
        var ends: [Completion] = []
        for moment in moments {
            switch moment {
            case .launch(let command, isCommand: true, let time):
                began.note(time, for: command)
            case .landing(let task, let isWhole, let time):
                guard let start = began.removeValue(forKey: task) else { continue }
                lastEnded = max(lastEnded ?? time, time)
                if isWhole { ends.append(Completion(ended: time, seconds: max(0, time - start))) }
            default: break
            }
        }
        return ends
    }

    /// Whether at least one of them went on after this moment.
    func isAtWork(after time: Double) -> Bool { !began.isEmpty || lastEnded ?? -.infinity > time }
}
