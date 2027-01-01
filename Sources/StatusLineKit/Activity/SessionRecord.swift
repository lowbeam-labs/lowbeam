import Foundation

/// What the hooks have heard of a session. Many of them can run at the same moment, so they take turns.
struct SessionRecord {
    /// All times are in seconds since 1970, and they are those of the events. The hooks can get to work in another
    /// order.
    struct State: Codable, Equatable {
        struct Agent: Codable, Equatable {
            /// Nil when it was at work before anybody listened.
            var began: Double?
            /// When it was last in a list of what goes on in the background.
            var listedAt: Double?
            /// The ID of the process of Claude Code that it is at work in. Nil when nobody has noted it.
            var process: Int32?
            /// For how many seconds the Mac had been asleep when it began, since that was started.
            var asleep: Double?

            /// Whether its process has ended, and so has the agent, unless the session has gone on in the background:
            /// then the next process has taken it over, and tells of it in a list. `start` says when a process was
            /// started, if it is still running. Its ID can be that of another one by now, but not of one that is going
            /// to start: then the clock was set back. https://code.claude.com/docs/en/agent-view#the-supervisor-process
            func isCutOff(at time: Double, _ start: (Int32) -> Double?) -> Bool {
                guard let process, let known = [began, listedAt].compactMap(\.self).max() else { return false }
                return start(process).map { known < $0 && $0 <= time } ?? true
            }
        }

        /// What concerns only one process of Claude Code. Two windows can have the same session open, and each of them
        /// has turns of its own.
        struct Window: Codable, Equatable {
            /// Its ID.
            var process: Int32
            /// When it has last taken the session up again. Nil when it has begun it, or nobody has heard of that.
            var resumedAt: Double?
            /// When its last turn ended, what else was still going on in the background then, and when Claude goes on
            /// by itself.
            fileprivate(set) var turnEnded = 0.0
            fileprivate(set) var background: [BackgroundTask] = []
            fileprivate(set) var schedules: [Schedule] = []
            fileprivate(set) var trouble: Trouble?

            /// Whether it is about the time after the last turn. When it is much older than that, the clock was set
            /// back.
            fileprivate func isNews(at time: Double) -> Bool { time > turnEnded || turnEnded - time > State.delay }
        }

        private static let timeLimit = 50
        /// There are not many of them.
        private static let windowLimit = 10
        /// No hook is later than this many seconds.
        private static let delay = 600.0

        /// The subagents at work, by their IDs.
        private(set) var atWork: [String: Agent] = [:]
        /// When others have ended in the last minutes.
        private var ended: [String: Double] = [:]
        /// Those that were stopped. No hook hears of that: they are only missing in the next list.
        private(set) var stopped: Set<String> = []
        /// How long the last ones took, in seconds.
        private(set) var agentTimes: [Double] = []

        /// How often the context was compacted since somebody listens.
        private(set) var compactions = 0
        /// Nil when there is no task list, as with most models.
        private(set) var steps: StepList?
        /// The one that something was heard of last is the last one. Nil before the first one.
        private var windows: [Window]?

        /// Whether nobody would miss it.
        var isBlank: Bool {
            var blank = State()
            blank.windows = windows?.map { Window(process: $0.process, turnEnded: $0.turnEnded) }
            return self == blank
        }

        /// What was heard of a process. One that nobody has heard of goes on from the last one.
        func window(of process: Int32) -> Window {
            if let known = windows?.last(where: { $0.process == process }) { return known }
            var window = windows?.last ?? Window(process: process)
            (window.process, window.resumedAt) = (process, nil)
            return window
        }

        /// Takes something that has happened at this time in a process with this ID. `start` says when a process was
        /// started that is still running, and `asleep` for how many seconds the Mac was asleep since it was started.
        mutating func take(
            _ event: HookEvent, at time: Double, in process: Int32 = 0, start: (Int32) -> Double? = { _ in nil },
            asleep: Double = 0
        ) {
            ended = ended.filter { time - $0.value < Self.delay }
            let known = window(of: process)
            var window = known
            switch event.kind {
            // A compaction starts nothing anew.
            case .sessionStart: if event.source != "compact" { begin(event.source, at: time, in: &window) }
            case .subagentStart: event.agent.map { begin($0, at: time, in: process, asleep) }
            case .subagentStop:
                guard let agent = event.agent else { return }
                if !event.isHelper { end(agent, at: time, asleep) }
                compare(with: event.background, leavingOut: agent, at: time, in: process, start, isComplete: false)
            case .stop: endTurn(event, at: time, in: &window, start)
            // An agent can go wrong in ways that say nothing about the session.
            case .stopFailure:
                if event.agent == nil, window.isNews(at: time) {
                    window.trouble = Trouble(error: event.error ?? "", time: time)
                }
            // The context of a subagent is none of this one's.
            case .postCompact: if event.agent == nil { compactions += 1 }
            case .taskCreated, .taskCompleted:
                guard let step = event.task else { return }
                var list = steps ?? StepList()
                if event.kind == .taskCreated { list.open(step, at: time) } else { list.close(step, at: time) }
                steps = list
            }
            guard window != known else { return }
            let others = (windows ?? []).filter { $0.process != process }
            windows = (others + [window]).suffix(Self.windowLimit)
        }

        /// Nothing goes on in a process that begins anew, but Claude Code makes schedules again when a session is taken
        /// up.
        private mutating func begin(_ source: String?, at time: Double, in window: inout Window) {
            for (id, agent) in atWork
            where max(agent.began ?? 0, agent.listedAt ?? 0) < time && agent.process ?? window.process == window.process
            {
                stop(id, at: time)
            }
            if source != "startup" { window.resumedAt = time }
            guard window.isNews(at: time) else { return }
            window.background = []
            if source != "resume" { window.schedules = [] }
        }

        private mutating func endTurn(
            _ event: HookEvent, at time: Double, in window: inout Window, _ start: (Int32) -> Double?
        ) {
            if let former = window.trouble, former.time < time { window.trouble = nil }
            if window.isNews(at: time) {
                (window.turnEnded, window.background) = (time, event.background?.others ?? [])
                window.schedules = event.schedules
            }
            compare(with: event.background, at: time, in: window.process, start, isComplete: true)
        }

        // MARK: Agents

        private mutating func begin(_ agent: String, at time: Double, in process: Int32, _ asleep: Double) {
            // Its end was heard of first.
            if let end = ended[agent], end > time {
                remember(end - time)
                return
            }
            ended[agent] = nil
            stopped.remove(agent)
            // When it was started once more, that counts, whichever is heard of first.
            atWork[agent, default: Agent()].began = max(time, atWork[agent]?.began ?? 0)
            atWork[agent]?.process = process
            atWork[agent]?.asleep = asleep
        }

        private mutating func end(_ agent: String, at time: Double, _ asleep: Double) {
            let began = atWork[agent]?.began
            // It has been started once more since then.
            if let began, began > time { return }
            if let began { remember(time - began - max(0, asleep - (atWork[agent]?.asleep ?? asleep))) }
            atWork[agent] = nil
            stopped.remove(agent)
            ended[agent] = time
        }

        /// Somebody has ended it before it was done.
        private mutating func stop(_ agent: String, at time: Double) {
            atWork[agent] = nil
            stopped.insert(agent)
            ended[agent] = time
        }

        private mutating func remember(_ seconds: Double) {
            agentTimes = (agentTimes + [seconds]).suffix(Self.timeLimit)
        }

        /// Whoever was in an earlier list and is missing in this one has been stopped. At the end of a turn that goes
        /// for all: then nobody can be at work but in the background. Only a teammate is never found in it. An agent
        /// that has just ended can still be in a list, but only its start brings it back. A list says nothing about the
        /// agents of another process, as long as that is running.
        private mutating func compare(
            with list: HookEvent.Background?, leavingOut leaver: String? = nil, at time: Double, in process: Int32,
            _ start: (Int32) -> Double?, isComplete: Bool
        ) {
            guard let list else { return }
            let listed = list.agents.filter { $0 != leaver }
            for (id, agent) in atWork
            where !listed.contains(id) && agent.began ?? 0 < time
                && (agent.process ?? process == process || agent.isCutOff(at: time, start))
            {
                let wasListed = agent.listedAt.map { $0 < time } ?? false
                if wasListed || isComplete && !list.hasTeammates { stop(id, at: time) }
            }
            for id in listed where ended[id] == nil {
                atWork[id, default: Agent()].listedAt = max(time, atWork[id]?.listedAt ?? 0)
                atWork[id]?.process = process
            }
        }
    }

    /// Has to last for as long as a session can go on.
    var cache: Cache
    /// When a process was started, in seconds since 1970. Nil when there is none with this ID.
    var start: (Int32) -> Double? = { RunningProgram(id: $0)?.start.timeIntervalSince1970 }
    /// For how many seconds the Mac was asleep since it was started.
    var asleep: () -> Double = { MacSleep.total }

    func state(of session: String) -> State {
        (try? Data(contentsOf: file(of: session)))?.kept() ?? State()
    }

    /// `process` is the ID of the one that tells of it.
    func record(_ event: HookEvent, at time: Date, in process: Int32) {
        let file = file(of: event.session)
        let folder = file.deletingLastPathComponent()
        // Of most sessions that no window shows, there is nothing to remember.
        var first = State()
        first.take(event, at: time.timeIntervalSince1970, in: process)
        guard !first.isBlank || FileManager.default.fileExists(atPath: folder.path) else { return }
        _ = try? FolderLock.holding(folder, patience: .seconds(8)) {
            let former = state(of: event.session)
            var state = former
            state.take(event, at: time.timeIntervalSince1970, in: process, start: start, asleep: asleep())
            if state != former { try JSONEncoder().encode(state).writeWhole(to: file) }
        }
    }

    private func file(of session: String) -> URL {
        cache.folder(for: "record\n\(session)").appending(path: "record.json")
    }
}
