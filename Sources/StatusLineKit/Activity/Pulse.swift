/// What one session says about itself at every refresh, so that each window can show what all of them do together.
struct Pulse: Codable, Equatable {
    /// What a session had cost at some moment, in US dollars.
    struct Cost: Codable, Equatable {
        var time: Double
        var dollars: Double
    }

    /// Over how many seconds the cost of an hour is measured, and how far apart the moments are.
    private static let span = 600.0
    private static let step = 30.0

    var session: String
    /// Seconds since 1970.
    var time: Double
    var agentsRunning = 0
    var tokensPerMinute = 0
    /// Whether anything goes on in it. Otherwise it waits for the user.
    var isWorking = false
    /// The last minutes, the oldest first.
    private(set) var costs: [Cost] = []

    /// Goes on from what the session has said before.
    mutating func take(cost dollars: Double, after former: Pulse?) {
        // What is much older says nothing about now, as after a night.
        var known = (former?.costs ?? []).filter {
            $0.dollars <= dollars && (0..<2 * Self.span).contains(time - $0.time)
        }
        // The first of them is what the last one is compared with, so it can be a little older.
        while known.count > 1, time - known[1].time >= Self.span { known.removeFirst() }
        // The last one only stays when it is far enough from the one before it.
        if known.count > 1, known[known.count - 1].time - known[known.count - 2].time < Self.step { known.removeLast() }
        costs = known + [Cost(time: time, dollars: dollars)]
    }

    /// Nil until there is enough to go by.
    var dollarsPerHour: Double? {
        guard let first = costs.first, let last = costs.last, last.time - first.time >= Self.step * 2 else {
            return nil
        }
        return (last.dollars - first.dollars) / (last.time - first.time) * 3600
    }
}
