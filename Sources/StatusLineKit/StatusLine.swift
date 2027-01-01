import Foundation

/// From Claude Code's JSON to the text it shows. The clock, the environment, git, and everything that is kept from one
/// refresh to the next come in from outside.
package struct StatusLine {
    var environment: [String: String]
    var configuration = Configuration()
    /// The one of Claude Code, which goes with the window.
    var theme: String?
    /// When Claude Code has said what the input says: it starts this program with that. On a busy Mac, seconds can pass
    /// until somebody reads it, and hours on one that falls asleep in that moment. Nil when nobody knows.
    var asked: Date?
    var now: Date
    var calendar: Calendar
    /// Whether the user's clock counts to 24, or to 12 with AM and PM.
    var hasTwentyFourHours = false
    /// Whether Claude Code compacts a session by itself, and when. The folder that it was started in can say so, too.
    var autoCompact: (_ project: String?) -> AutoCompact = { _ in AutoCompact() }
    /// Where to say we are when the input does not.
    var workingDirectory: String
    var git: (_ directory: String, SessionReference) -> GitStatus?
    /// Adds what the session has cost to the ledger and says what all of them have.
    var spending: (CostLedger.Look) -> CostLedger.Totals
    /// Who pays for a session, by how it gets to Claude.
    var account: (StatusInput) -> String? = { _ in nil }
    /// What is worth building next where a session works. Nil when suggestions are turned off.
    var nextStep: (StatusInput) -> NextStep?
    /// What from the world of AI would help most there. Nil when upgrades are turned off.
    var upgrade: (StatusInput) -> UpgradeStep? = { _ in nil }
    /// Takes the effort level a session is set to.
    var rememberEffort: (_ level: String, _ session: String) -> Void = { _, _ in }
    /// What a session is about now, as far as that is known. Without a conversation, nobody looks.
    var subject: (SessionReference) -> Subject? = { _ in nil }
    /// What is known of the limits, from this session and from all others.
    var limits: (StatusInput) -> LimitReadings = { LimitReadings(known: $0.limits.mapValues { .open($0, nil) }) }
    /// What is going on, in this session and in all of them.
    var activity: (StatusInput, Goal?) -> Activity? = { _, _ in nil }
    /// What GitHub says about a pull request, whose last commit there is this one, as far as is known in the directory.
    var pullRequestDetails: (StatusInput.PullRequest, _ directory: String, _ commit: String?) -> PullRequestDetails? = {
        _, _, _ in nil
    }
    /// What the models cost.
    var prices: () -> [ModelPrice] = { [] }

    package func render(_ json: Data) -> String {
        let terminal = Terminal(environment: environment)
        let renderer = ANSIRenderer(palette: configuration.palette(theme: theme), depth: terminal.depth)
        return lines(for: json).map { renderer.render($0) + "\n" }.joined()
    }

    func lines(for json: Data) -> [Line] {
        let terminal = Terminal(environment: environment)
        let columns = terminal.lineWidth
        let home = environment["HOME"]
        guard var input = StatusInput(json: json, workingDirectory: workingDirectory) else {
            return [
                StatusLayout.unreadable(
                    directory: workingDirectory, home: home, columns: columns, arrangement: configuration.arrangement)
            ]
        }
        let now = now.timeIntervalSince1970
        // What is on no line is not looked up.
        let arrangement = configuration.arrangement
        // The session has gone on since then.
        if let asked { input.duration = input.duration.map { $0 + max(0, now - asked.timeIntervalSince1970) } }
        // They come first, because they also say how the session is paid for, and so are the runs that begin below.
        let limits = limits(input)
        // Before the first answer there is no conversation to look at, but in a session that is resumed the topic is
        // known.
        var reference = input.reference
        if !input.hasAnswer { reference.transcript = nil }
        // What a session is about also says what is to be counted in it.
        let subject = arrangement.shows(.work, .arrival) ? subject(reference) : nil
        input.sessionName = subject?.topic ?? input.sessionName
        let git = arrangement.shows(.project, .pullRequest) ? git(input.directory, reference) : nil
        let pullRequest = arrangement.shows(.pullRequest) ? input.pullRequest : nil
        var layout = StatusLayout(
            input: input,
            git: git,
            pullRequestDetails: pullRequest.flatMap { pullRequestDetails($0, input.directory, git?.pushedCommit) },
            activity: activity(input, subject?.goal),
            prices: input.cache != nil && arrangement.shows(.context) ? prices() : [],
            now: now,
            calendar: calendar,
            hasTwentyFourHours: hasTwentyFourHours,
            autoCompact: autoCompact(reference.start),
            limits: limits,
            repoNames: configuration.repoNames,
            nextStep: arrangement.shows(.suggestion) ? nextStep(input) : nil,
            upgrade: arrangement.shows(.upgrade) ? upgrade(input) : nil,
            home: home,
            arrangement: arrangement,
            mistake: configuration.mistakes.first)
        if let cost = input.cost, let duration = input.duration, let session = input.session {
            layout.spending = spending(
                .init(
                    session: session, cost: cost, time: now, duration: duration,
                    period: layout.activity?.counted ?? .session,
                    account: limits.isOnPlan == true ? nil : account(input)))
        }
        if let effort = input.effort, let session = input.session { rememberEffort(effort, session) }
        return layout.lines(columns: columns, limit: terminal.lineLimit(chosen: arrangement.height))
    }
}
