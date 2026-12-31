import Foundation

/// What a window has asked to be looked up in the background, so that it neither asks at every refresh nor pays for
/// many projects at once.
struct RequestBook {
    struct Request: Codable, Equatable {
        /// The folder of the codebase it was for, or nil where there is none.
        var root: String?
        var at: Date
        /// How much had been said by then, or nil before the first message.
        var tokens: Int?
        /// How often it was asked for since the first message.
        var count: Int
    }

    enum Outcome: Equatable {
        /// A run is on its way: it was asked for now, or so lately that it may not have begun.
        case underway(Request)
        /// It is time, but the session has asked for another project only just now.
        case postponed
        /// It is not time. The request is the last one, if there was any.
        case idle(Request?)
    }

    /// How long a run may need to begin.
    static let startup: TimeInterval = 30
    /// How long a session waits before it asks for the next project.
    static let pause: TimeInterval = 600

    var cache: Cache
    /// What it is about. Each kind of request has pages of its own.
    var name: String
    /// The ID of the process of Claude Code. Two windows can have the same session open, and nobody uses either.
    var process: Int32

    /// Asks if it is due. `lastWord` is when a run for this has last reported anything.
    func ask(
        for root: String?, in session: String, tokens: Int?, lastWord: Date?, now: Date,
        ifDue isDue: (Request?) -> Bool,
        run: () -> Void
    ) -> Outcome {
        // A window that has not asked for anything itself goes on from the last one that has: the session can have been
        // opened again.
        let ofAll = "\(name)\n\(session)"
        let own = "\(ofAll)\n\(process)"
        let requests: [Request] = cache.value(for: own) ?? cache.value(for: ofAll) ?? []
        let last = requests.first { $0.root == root }
        if let last, lastWord.map({ $0 < last.at }) ?? true, !now.isOver(Self.startup, since: last.at) {
            return .underway(last)
        }
        guard isDue(last) else { return .idle(last) }
        let others = requests.filter { $0.root != root }
        guard others.allSatisfy({ now.isOver(Self.pause, since: $0.at) }) else { return .postponed }

        let count = tokens == nil ? 0 : (last?.count ?? 0) + 1
        let request = Request(root: root, at: now, tokens: tokens, count: count)
        let isAsked = cache.store(others + [request], for: own) {
            cache.store(others + [request], for: ofAll)
            run()
        }
        return isAsked ? .underway(request) : .idle(last)
    }
}
