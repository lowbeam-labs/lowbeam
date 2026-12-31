/// When the work at hand is going to be done, and what says so. All times are in seconds.
enum Arrival: Equatable {
    /// Nothing is being worked on. `at` is when the last request was over, since 1970. `unfinished` is what it has not
    /// come to the end of, and `beside` what goes on in the background all the same, without anybody waiting for it.
    /// `paused` is for how much of that time Claude had to wait for the user or for a usage limit.
    case over(
        Request.Ending, at: Double, took: Double?, paused: Double = 0, unfinished: Plan? = nil, beside: [String] = [])
    /// So much time from now. The level says whether it takes longer than usual.
    case expected(in: Double, Basis, Level)
    /// It goes on when the user has answered.
    case answer
    /// It goes on by itself with the next round, as with /loop. Nil when nobody can say when that is.
    case round(Schedule.Round?)
    /// It goes on by itself after a pause, which is over then, in seconds since 1970. Nil when nobody can say when that
    /// is: when a usage limit has reset.
    case pause(until: Double?)
    /// It goes on when there is news from something in the background.
    case news

    enum Basis: Equatable {
        /// What was counted, and how long each of them takes.
        case plan(Plan, each: Double)
        /// By then, so many of the earlier ones were done that took as long as this one so far.
        case similar(Kind, Int, of: Int)
        /// Fewer than three took as long as this one so far.
        case guess(Comparison)
    }

    /// How much there is to compare with.
    enum Comparison {
        case nothing, little, enough
    }

    /// What is compared with others like it.
    enum Kind: String {
        case request, agent, command
    }

    /// Things of one kind that go on at the same time. `running` is for how long each of them has been going on. `past`
    /// says how long earlier ones took, in several lists: the first one with enough that took as long counts.
    typealias Group = (kind: Kind, running: [Double], past: [[Double]])

    /// Fewer than this are a coincidence.
    private static let leastCases = 3
    /// "Done by" is a promise, so it has to hold in three of four cases.
    private static let share = 0.75
    /// When nothing is known but how long something has taken so far, this is what keeps the same promise.
    private static let patience = 3.0
    /// When only this share of them took as long, this one is slower than usual, and much slower.
    private static let lateness = (usual: 0.25, greatest: 0.05)

    /// It is over when the last thing is. Nil when nothing is going on.
    static func expected(_ groups: [Group]) -> Arrival? {
        groups.flatMap { group in group.running.map { expected(group.kind, running: $0, past: group.past) } }
            .max { $0.seconds < $1.seconds }.map { .expected(in: $0.seconds, $0.basis, $0.level) }
    }

    private static func expected(
        _ kind: Kind, running: Double, past: [[Double]]
    ) -> (seconds: Double, basis: Basis, level: Level) {
        for past in past {
            guard let bound = bound(past, running: running) else { continue }
            return (bound.seconds, .similar(kind, bound.count, of: bound.of), level(running, among: past))
        }
        let past = past.max { $0.count < $1.count } ?? []
        let level = level(running, among: past)
        let comparison: Comparison = past.count < leastCases ? .nothing : level == .good ? .little : .enough
        return (patience * max(60, running), .guess(comparison), comparison == .enough ? level : .warning)
    }

    /// By how many of them took as long. This one counts as one of them, so that a few earlier ones do not say too
    /// much.
    private static func level(_ running: Double, among past: [Double]) -> Level {
        let share = Double(past.count { $0 > running } + 1) / Double(past.count + 1)
        return share > lateness.usual ? .good : share > lateness.greatest ? .warning : .critical
    }

    /// Whether anything can be said about something that has been going on for so long.
    static func isKnown(running: Double, past: [[Double]]) -> Bool {
        past.contains { bound($0, running: running) != nil }
    }

    /// The time by which most of those were done that took as long as this one so far.
    private static func bound(_ past: [Double], running: Double) -> (seconds: Double, count: Int, of: Int)? {
        let alike = past.filter { $0 > running }.sorted()
        guard alike.count >= leastCases else { return nil }
        let count = Int((Double(alike.count) * share).rounded(.up))
        return (alike[count - 1] - running, count, alike.count)
    }
}
