/// Claude's own task list, which an agent team shares with its session. All times are in seconds since 1970.
struct StepList: Codable, Equatable {
    private struct Step: Codable, Equatable {
        var opened: Double
        /// When it was done, and when it was last done once more: somebody can take it up again.
        var closed: Double?
        var closedAgain: Double?
    }

    /// Nobody works on more than so many at a time, and some are never done.
    static let limit = 1000

    /// By their IDs.
    private var steps: [String: Step] = [:]

    mutating func open(_ id: String, at time: Double) {
        // Its end can be heard of first.
        let ends = [steps[id]?.closed, steps[id]?.closedAgain].map { end in end.flatMap { $0 >= time ? $0 : nil } }
        steps[id] = Step(opened: time, closed: ends[0], closedAgain: ends[1])
        if steps.count > Self.limit, let oldest = steps.min(by: { $0.value.opened < $1.value.opened }) {
            steps[oldest.key] = nil
        }
    }

    mutating func close(_ id: String, at time: Double) {
        let ends = [steps[id]?.closed, steps[id]?.closedAgain, time].compactMap(\.self).sorted()
        steps[id] = Step(
            opened: steps[id]?.opened ?? time, closed: ends.first, closedAgain: ends.dropFirst().last)
    }

    /// How far it is for a request that has begun at this time. What is left of an earlier one only counts when
    /// somebody goes on with it: Claude often leaves a list at that. Nil when nothing is left. No hook hears of it when
    /// somebody takes a step up, for the first time or again, or takes it off the list.
    func plan(
        since request: Double?, opened: [String: Double] = [:], dropped: [String: Double] = [:], breaks: [Break] = [],
        now: Double
    ) -> Plan? {
        let there = steps.compactMap { id, step -> Step? in
            guard dropped[id].map({ $0 < step.opened }) ?? true else { return nil }
            // It is done unless somebody has taken it up again since then.
            let end = [step.closed, step.closedAgain].compactMap(\.self).first { $0 > opened[id] ?? -.infinity }
            return Step(opened: step.opened, closed: end)
        }.sorted { $0.opened < $1.opened }
        let start = request ?? .infinity
        let new = there.filter { $0.opened >= start }
        let former = Self.lastPart(of: there.filter { $0.opened < start })
        let isUnfinished = former.contains { $0.closed ?? .infinity >= start }
        let goesOn = new.isEmpty || Self.plan(of: former, breaks, since: request).isAtHand(since: request, now: now)
        let plan = Self.plan(of: isUnfinished && goesOn ? former + new : new, breaks, since: request)
        return plan.done < plan.total ? plan : nil
    }

    /// Those that were added since there was last nothing left to do.
    private static func lastPart(of steps: [Step]) -> [Step] {
        var first = 0
        var end = -Double.infinity
        for (index, step) in steps.enumerated() {
            if end < step.opened { first = index }
            end = max(end, step.closed ?? .infinity)
        }
        return Array(steps[first...])
    }

    private static func plan(of steps: [Step], _ breaks: [Break], since request: Double?) -> Plan {
        let plan = { (course: Plan.Course, request: Double?) in
            Plan(course, of: steps.count, unit: "steps", without: breaks, since: request)
        }
        let ends = steps.compactMap(\.closed).sorted()
        let course = [(time: steps.first?.opened ?? 0, done: 0)] + ends.enumerated().map { (time: $1, done: $0 + 1) }
        if let request, let last = ends.last, last >= request {
            // What was done before a break says nothing about the pace after it.
            let before = course.filter { $0.time < request }
            if let latest = before.last, !plan(before, nil).isAtHand(since: nil, now: request) {
                return plan([(request, latest.done)] + course.dropFirst(before.count), request)
            }
        }
        return plan(course, request)
    }
}
