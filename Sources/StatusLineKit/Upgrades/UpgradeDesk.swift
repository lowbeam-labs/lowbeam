import Foundation

/// Knows what to say about the one thing from the world of AI that would help most here, and has it looked for when a
/// session is opened or goes on, as often as a find stands.
package struct UpgradeDesk {
    package enum Failure: String, OwnFailure {
        case isOffline = """
            AI upgrades come from public pages, and with CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC nobody may fetch them.
            """
        case isTurnedOff = """
            AI upgrades are turned off. To turn them on, type /lowbeam turn on the ideas in Claude Code, or run \
            ~/.claude/bin/lowbeam --set upgrades sonnet
            """
        case isLooking = "An AI upgrade is being looked for right now, and the status line shows it when it is there."
        case hasFailed = """
            The last look for an AI upgrade failed, and another one follows by itself. To see what is wrong, run this in \
            the folder of the project: ~/.claude/bin/lowbeam --scout
            """
        case noneYet = """
            There is no AI upgrade yet. One is looked for once the line "AI upgrade" is shown in a session here.
            """
        case isSettled = "This one is settled already. The status line looks for the next one."
        case isAnother = """
            The status line has one by now, and that stays. If that is the one that the user means, ask for it first, \
            without "settled".
            """

        package var description: String { rawValue }
    }

    /// What a session was told about, which can be another find than the one it shows by now.
    private struct Report: Codable {
        /// The path of the log.
        var log: String
        /// The ID of the entry in the lists. Empty when there was none.
        var id: String
    }

    /// Where the logs of all codebases are.
    var folder: URL
    /// For the setup of the user in general. It stands in where there is no codebase, or nothing for it yet.
    var general: UpgradeLog
    var settled: SettledUpgrades
    var home: String?
    /// Remembers what each session has asked for, shows and was told about, for as long as it can go on.
    var cache: Cache
    /// The ID of the process of Claude Code that shows it.
    var process: Int32
    /// Has somebody look, for the codebase or else for the setup in general.
    var ask: (_ codebase: Codebase?, _ reference: SessionReference) -> Void
    /// Whether it is clear yet who pays for it.
    var isPayerKnown = true

    func log(of codebase: Codebase) -> UpgradeLog {
        UpgradeLog(folder: folder.appending(path: codebase.root, directoryHint: .isDirectory))
    }

    func step(for input: StatusInput, now: Date) -> UpgradeStep {
        let codebase = Codebase(around: input.directory, startedIn: input.start, home: home)
        // The one for the codebase, if there is any, and the one that stands in for it.
        let logs = [codebase.map(log), general].compactMap(\.self)
        var states = logs.map(\.state)
        // What was settled in another project is settled here, too.
        for index in logs.indices {
            guard let find = states[index].current(at: now), settled.contains(find) else { continue }
            _ = try? logs[index].settle(find.item.id)
            states[index] = logs[index].state
        }
        let outcome = (isPayerKnown ? input.session : nil).map { session in
            book.ask(
                for: codebase?.root, in: session, tokens: input.contextTokens, lastWord: states[0].look?.at, now: now,
                ifDue: { last in
                    !logs[0].isBeingWritten
                        && isDue(states, for: codebase, after: last, tokens: input.contextTokens, now: now)
                },
                run: { ask(codebase, input.reference) })
        }
        for (log, state) in zip(logs, states) {
            guard let find = state.current(at: now) else { continue }
            if let session = input.session { remember(log, of: session) }
            return .find(find)
        }
        if logs.contains(where: \.isBeingWritten) { return .awaited }
        return switch outcome {
        case .underway: .awaited
        case .postponed, nil: .postponed
        case .idle: .failed
        }
    }

    /// The first state is that of the log that is asked for, and the last one that of the setup in general.
    private func isDue(
        _ states: [UpgradeLog.State], for codebase: Codebase?, after last: RequestBook.Request?, tokens: Int?, now: Date
    ) -> Bool {
        guard states[0].isDue(now: now) else { return false }
        guard let last else { return true }
        // A session that nobody uses does not look for anything.
        guard tokens != last.tokens else { return false }
        // In a folder that nothing marks there may be no code. Then whoever looked has done it for the setup in
        // general.
        return codebase?.isMarked != false || states[0].look != nil || states[states.count - 1].isDue(now: now)
    }

    /// What a session shows, with everything that is known about it. Whatever is said about it next is about this one.
    /// Where there is none, it is worth waiting for one that is on its way, which `announce` can tell the user.
    package func report(
        of session: String?, in directory: String, now: @autoclosure () -> Date = Date(), patience: Duration = .zero,
        announce: () -> Void = {}
    ) throws -> String {
        let root = Codebase(around: directory, home: home)?.root
        let logs = logs(around: directory)
        Waiting.wait(patience, announce: announce) {
            guard shown(in: session, directory, at: now()).current(at: now()) == nil else { return false }
            if logs.contains(where: \.isBeingWritten) { return true }
            return session.flatMap { book.lastRequest(for: root, in: $0) }.map {
                RequestBook.isStarting(since: $0, lastWord: logs.compactMap { $0.look?.at }.max(), now: now())
            } ?? false
        }
        let log = shown(in: session, directory, at: now())
        let current = log.current(at: now())
        // None counts as well: what comes later is not what the session was told about.
        if let session {
            cache.store(Report(log: log.folder.path, id: current?.item.id ?? ""), for: key("explained", session))
        }
        guard let find = current else { throw reason(in: logs) }
        let day = find.item.date.map { ", " + $0.formatted(.iso8601.year().month().day()) } ?? ""
        let installs = find.item.installs.map { ", \(Reading.count($0)) installs" } ?? ""
        var lines = ["AI upgrade: \(find.text)"]
        if !find.why.isEmpty { lines.append("Why here: \(find.why)") }
        lines.append("Proof, from \(find.item.source)\(day)\(installs): \(find.item.text)")
        if let link = find.item.link.flatMap({ Link($0) }) { lines.append("Page: \(link.address)") }
        if find.item.kind == .plugin { lines.append("Plugin: \(find.name)@claude-plugins-official") }
        return lines.joined(separator: "\n")
    }

    /// Makes room for the next one, which is looked for as soon as the session goes on. The one that the session was
    /// told about does not come back, here or in any other project. Says what the status line does now: it can show
    /// another one by then.
    package func settle(_ session: String, in directory: String, now: Date = Date()) throws -> String {
        let report: Report? = cache.value(for: key("explained", session))
        if report?.id.isEmpty == true, shown(in: session, directory, at: now).current(at: now) != nil {
            throw Failure.isAnother
        }
        let log =
            report.map { UpgradeLog(folder: URL(filePath: $0.log, directoryHint: .isDirectory)) }
            ?? shown(in: session, directory, at: now)
        guard let id = report?.id ?? log.current(at: now)?.item.id,
            let find = log.finds.last(where: { $0.item.id == id })
        else { throw Failure.noneYet }
        guard !find.isSettled else { throw Failure.isSettled }
        try settled.add(find)
        try log.settle(id)
        return shown(in: session, directory, at: now).current(at: now) == nil
            ? "Settled. The status line looks for the next one." : "Settled. The status line shows another one by now."
    }

    private var book: RequestBook { RequestBook(cache: cache, name: "scouted", process: process) }

    /// The one for the codebase around a directory, if there is any, and the one for the setup in general.
    private func logs(around directory: String) -> [UpgradeLog] {
        [Codebase(around: directory, home: home).map(log), general].compactMap(\.self)
    }

    /// Why there is none in any of them.
    private func reason(in logs: [UpgradeLog]) -> Failure {
        if logs.contains(where: \.isBeingWritten) { return .isLooking }
        return logs.contains { $0.look?.failures ?? 0 > 0 } ? .hasFailed : .noneYet
    }

    private func shown(in session: String?, _ directory: String, at now: Date) -> UpgradeLog {
        let path: String? = session.flatMap { cache.value(for: key("upgrade", $0)) }
        if let path { return UpgradeLog(folder: URL(filePath: path, directoryHint: .isDirectory)) }
        let own = Codebase(around: directory, home: home).map(log)
        return own.flatMap { $0.current(at: now) == nil ? nil : $0 } ?? general
    }

    private func remember(_ log: UpgradeLog, of session: String) {
        let known: String? = cache.value(for: key("upgrade", session))
        if known != log.folder.path { cache.store(log.folder.path, for: key("upgrade", session)) }
    }

    private func key(_ purpose: String, _ session: String) -> String { "\(purpose)\n\(session)" }
}
