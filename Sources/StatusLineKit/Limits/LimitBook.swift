import Foundation

/// Keeps what the sessions hear of their limits. Claude Code reports a limit with an answer and drops it when its
/// window ends, so without this, a limit would come and go for no reason that anybody could see.
struct LimitBook {
    /// What a process of Claude Code has heard in a session so far.
    private struct Page: Codable, Equatable {
        struct Entry: Codable, Equatable {
            var limit: StatusInput.Limit
            var resetsAt: Double
            /// When the session first heard this number, which an idle one repeats for as long as it is open. Nil when
            /// it had the number already at the first look.
            var heardAt: Double?

            /// The end of a window can differ by a second from one answer to the next.
            func isInWindow(endingAt time: Double) -> Bool { abs(resetsAt - time) < 60 }
        }

        var process: Int32
        /// How long the session had waited for answers by then, in milliseconds. It grows with every one of them.
        var answerTime = 0.0
        /// Whether somebody has seen it hear of its limits, or of none. Until then it goes on from what was noted when
        /// the session was left, and much can have changed since.
        var hasHeard = false
        /// Its limits, by their names.
        var limits: [String: Entry] = [:]
    }

    /// Two windows can have the same session open, but not many.
    private static let limit = 10

    /// Numbers that were heard at the same time can be this far apart. One that is lower means that the limit was
    /// raised, as after a change of the plan, or that its use was set back.
    private static let disorder = 3.0

    /// Has to last for as long as the longest window.
    var cache: Cache
    /// The folder with the settings of Claude Code, when it is not the usual one. Whoever has two accounts side by side
    /// has a folder for each of them.
    var account: String?
    /// The ID of the process that wants to know. Of two windows with the same session, one can have been idle for
    /// hours.
    var process: Int32

    func readings(for input: StatusInput, now: Date) -> LimitReadings {
        let time = now.timeIntervalSince1970
        let key = input.session.map { "limits\n\($0)" }
        let pages: [Page] = key.flatMap { cache.value(for: $0) } ?? []
        let former = pages.last { $0.process == process }
        var page = former ?? Page(process: process, limits: pages.last?.limits ?? [:])
        // An answer tells of every limit there is: one that it does not mention no longer applies. But whoever comes
        // later can have missed one: it is dropped when its window has ended.
        if input.hasNewAnswer, input.answerTime != page.answerTime, former != nil || !input.limits.isEmpty {
            (page.limits, page.hasHeard) = ([:], true)
        }
        page.answerTime = input.answerTime

        var readings = LimitReadings()
        for (kind, limit) in input.limits {
            guard let resetsAt = limit.resetsAt else {
                readings.known[kind] = .open(limit, nil)
                continue
            }
            let last = former?.limits[kind.rawValue].flatMap { $0.isInWindow(endingAt: resetsAt) ? $0 : nil }
            // What a session has at the first look can be old: it was open before, or it goes on from another one.
            var entry = Page.Entry(limit: limit, resetsAt: resetsAt, heardAt: former == nil ? nil : time)
            if let last, last.limit.percentage == limit.percentage { entry.heardAt = last.heardAt }
            page.limits[kind.rawValue] = entry
            if resetsAt > time {
                let isAnswer = former.map { $0.answerTime != input.answerTime || last == nil } ?? false
                let trend = trend(
                    of: kind, entry, after: last, isNewcomer: former != nil && last == nil, isAnswer: isAnswer, at: now)
                readings.known[kind] = .open(limit.with(trend), trend)
            }
        }
        if let key, page != former {
            // The one that has changed last is the last one.
            let others = pages.filter { $0.process != process }
            cache.store((others + [page]).suffix(Self.limit), for: key)
        }

        for kind in LimitKind.allCases where readings.known[kind] == nil {
            guard let entry = page.limits[kind.rawValue], entry.resetsAt <= time else { continue }
            // Its window has ended, and others may have heard of the next one. The windows of one account do not
            // overlap, and where two could be the next, nobody can say which one is.
            let next = openTrends(of: kind, at: time).filter { trend in
                kind.start(of: entry.limit.with(trend)).map { $0 >= entry.resetsAt - 60 } ?? false
            }
            readings.known[kind] = next.count == 1 ? .open(entry.limit.with(next[0]), next[0]) : .reset
        }
        if input.session != nil, readings.known.isEmpty {
            // They come with an answer. When there are none in it, the account has none that Claude Code tells of.
            readings.areAwaited = !page.hasHeard || !page.limits.isEmpty
        }
        if page.hasHeard {
            readings.isOnPlan = LimitKind.allCases.contains { $0.isOfPlan && page.limits[$0.rawValue] != nil }
        }
        return readings
    }

    /// What all sessions together know of a limit, with what this one has to add. `isNewcomer` is a session that has
    /// not had any number for this window before, and `isAnswer` says that the number has come with an answer just now.
    private func trend(
        of kind: LimitKind, _ entry: Page.Entry, after last: Page.Entry?, isNewcomer: Bool, isAnswer: Bool, at now: Date
    ) -> LimitTrend {
        let time = now.timeIntervalSince1970
        let percentage = entry.limit.percentage
        // One for each window that is open: sessions of two accounts have two.
        var trends = openTrends(of: kind, at: time)
        let known = trends.firstIndex { entry.isInWindow(endingAt: $0.resetsAt) }
        let index = known ?? trends.endIndex
        if known == nil {
            trends.append(LimitTrend(resetsAt: entry.resetsAt, percentage: percentage, heardAt: entry.heardAt))
        }

        // An answer can be behind those of other sessions, so an old session has to have less than it had itself.
        let hasLess = last.map { percentage <= $0.limit.percentage - Self.disorder } ?? isNewcomer
        if hasLess, percentage <= trends[index].percentage - Self.disorder {
            trends[index].setBack(to: percentage, now: time)
        } else if entry.heardAt ?? -.infinity >= trends[index].setBackAt ?? -.infinity {
            trends[index].record(percentage, heardAt: entry.heardAt)
        }
        if isAnswer { trends[index].confirmedAt = time }
        if trends != self.trends(of: kind) { cache.store(trends, for: self.key(kind)) }
        return trends[index]
    }

    private func openTrends(of kind: LimitKind, at time: Double) -> [LimitTrend] {
        trends(of: kind).filter { $0.resetsAt > time }
    }

    private func trends(of kind: LimitKind) -> [LimitTrend] { cache.value(for: key(kind)) ?? [] }

    private func key(_ kind: LimitKind) -> String {
        (["limit", kind.rawValue] + [account].compactMap(\.self)).joined(separator: "\n")
    }
}

extension StatusInput.Limit {
    /// The same limit with what all sessions know of it.
    fileprivate func with(_ trend: LimitTrend) -> StatusInput.Limit {
        .init(percentage: trend.percentage, resetsAt: trend.resetsAt, period: period, dollars: dollars)
    }
}
