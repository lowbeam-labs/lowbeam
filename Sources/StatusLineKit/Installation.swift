import Foundation

/// Where the installed tool keeps its files, and the parts that work with them.
struct Installation {
    let environment: [String: String]
    private let home: URL
    /// For what is worth more than what can be found again.
    private let data: URL
    /// The choices of the user.
    let configuration: Configuration
    /// Where Claude Code has its settings and skills: `~/.claude`, or the folder that somebody has chosen.
    let claudeFolder: URL
    fileprivate let otherClaudeFolder: String?
    /// The settings of the user there.
    fileprivate let settings: JSONObject?
    /// Whether a company or the user wants no traffic but what Claude itself needs:
    /// https://code.claude.com/docs/en/env-vars#variables
    let isOffline: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
        home = URL(filePath: environment["HOME"] ?? NSHomeDirectory(), directoryHint: .isDirectory)
        data = home.appending(path: "Library/Application Support/lowbeam")
        otherClaudeFolder = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        claudeFolder =
            otherClaudeFolder.map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? home.appending(path: ".claude", directoryHint: .isDirectory)
        settings = SettingsFiles.shared(in: claudeFolder)
        // Claude Code passes on what its settings say. Whoever types a command by hand has only the settings.
        let ban = "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"
        isOffline = [environment[ban], settings?.object("env")?.strings[ban]].contains { $0?.isEmpty == false }
        do {
            configuration = Configuration(
                json: try Data(contentsIfPresent: data.appending(path: "config.json")) ?? Data())
        } catch {
            configuration = Configuration(isDamaged: true, mistakes: ["config.json cannot be read"])
        }
    }

    /// The same for whoever is told what is wrong.
    fileprivate func readableConfiguration() throws -> Configuration {
        guard !configuration.isDamaged else { throw Configuration.Failure.isDamaged }
        return configuration
    }

    /// For what may be lost at any time.
    var cache: Cache { Cache(folder: home.appending(path: "Library/Caches/lowbeam")) }

    var ledger: CostLedgerFile { CostLedgerFile(folder: data) }

    var efforts: EffortLog { EffortLog(cache: sessions) }

    var limits: LimitBook {
        LimitBook(cache: sessions, account: otherClaudeFolder, process: RunningProgram.claudeCode)
    }

    private func signIn(startedIn start: String?) -> SignIn {
        SignIn(environment: environment, helpers: Array(access(startedIn: start).helpers.keys))
    }

    /// What /usage knows for a session that was started in a folder. Nil when nobody wants to see limits, when nobody may
    /// ask for them, and where there cannot be any.
    func usage(startedIn start: String?) -> UsageDesk? {
        guard configuration.arrangement.shows(.limits), !isOffline else { return nil }
        let signIn = signIn(startedIn: start)
        guard signIn.canBeLogin else { return nil }
        return UsageDesk(
            cache: sessions, book: limits, signIn: signIn,
            openedAt: RunningProgram(id: RunningProgram.claudeCode)?.start,
            ask: { launch(["--usage"] + [start].compactMap(\.self), in: "/") })
    }

    /// Who pays for such a session: all those that have the same folder of settings and get to Claude in the same way.
    func account(startedIn start: String?) -> String {
        ([otherClaudeFolder ?? ""] + signIn(startedIn: start).names).joined(separator: " ")
    }

    var keyChoice: KeyChoice {
        KeyChoice(
            cache: sessions, account: otherClaudeFolder, hasKey: !(environment[KeyChoice.variable] ?? "").isEmpty)
    }

    /// For what is to be known of a session when it is resumed. Claude Code keeps a conversation for 30 days after its
    /// last use, if nothing else is set.
    private var sessions: Cache { Cache(folder: data.appending(path: "sessions"), lifetime: 60) }

    /// Every codebase has a folder in here, at the path it has on disk.
    var codebases: URL { data.appending(path: "codebases", directoryHint: .isDirectory) }

    /// Nil when suggestions are turned off.
    var desk: SuggestionDesk? {
        guard configuration.suggestionModel != nil else { return nil }
        return SuggestionDesk(
            folder: codebases,
            home: environment["HOME"],
            cache: sessions,
            process: RunningProgram.claudeCode,
            ask: { launch(["--suggest"] + $1.arguments, in: $0?.root ?? "/") },
            isPayerKnown: keyChoice.isDeclined != nil)
    }

    /// Nil when upgrades are turned off, or nobody may fetch the lists.
    var upgrades: UpgradeDesk? {
        guard configuration.upgradeModel != nil, !isOffline else { return nil }
        return UpgradeDesk(
            folder: data.appending(path: "upgrades", directoryHint: .isDirectory),
            general: UpgradeLog(folder: setup),
            settled: settledUpgrades,
            home: environment["HOME"],
            cache: sessions,
            process: RunningProgram.claudeCode,
            ask: { launch(["--scout"] + $1.arguments, in: $0?.root ?? "/") },
            isPayerKnown: keyChoice.isDeclined != nil)
    }

    private var setup: URL { data.appending(path: "setup", directoryHint: .isDirectory) }

    var settledUpgrades: SettledUpgrades {
        SettledUpgrades(folder: data.appending(path: "settled", directoryHint: .isDirectory))
    }

    var radar: Radar { Radar(folder: data.appending(path: "radar", directoryHint: .isDirectory)) }

    fileprivate func access(startedIn start: String?) -> Access {
        Access(claudeFolder: claudeFolder, startedIn: start, home: environment["HOME"])
    }

    /// Runs Claude Code in the background, in the way in which it gets to its models in a session, and with what is
    /// forbidden there.
    fileprivate func run(
        _ run: BackgroundRun, _ input: String, in directory: String?, for reference: SessionReference, timeout: Duration
    ) -> CommandResult {
        var run = run
        run.access = access(startedIn: reference.start)
        if let directory {
            run.restrictions = Restrictions(
                claudeFolder: claudeFolder, codebase: directory,
                startedIn: reference.start ?? FileManager.default.currentDirectoryPath, home: environment["HOME"])
        }
        prepareEnvironment(for: run.access, in: reference.start ?? directory ?? "/")
        return run.command(program: Self.program)
            .run(in: directory ?? NSTemporaryDirectory(), input: input, timeout: timeout)
    }

    /// Asks for the limits of whoever has started a session in a folder.
    fileprivate func lookUpUsage(startedIn start: String?) {
        guard let desk = usage(startedIn: start) else { return }
        let access = access(startedIn: start)
        prepareEnvironment(for: access, in: start ?? "/")
        let command = UsageReport.command(settings: access.settings(program: Self.program))
        var result = CommandResult.notStarted
        // The night does not count when the Mac falls asleep in between.
        let time = SuspendingClock().measure {
            result = command.run(
                in: NSTemporaryDirectory(), input: UsageReport.question, timeout: .seconds(UsageDesk.timeout))
        }
        desk.update(result, took: time / .seconds(1), now: Date())
    }

    /// Puts there what a run needs to sign in.
    private func prepareEnvironment(for access: Access, in directory: String) {
        // Claude Code has passed them on already, and those of a project count more. They are only missing where it
        // keeps keys to itself, or somebody has typed this by hand.
        for (name, value) in access.environment { setenv(name, value, 0) }
        if keyChoice.isDeclined == true { unsetenv(KeyChoice.variable) }
        if let helper = access.headersHelper,
            case .finished(succeeded: true, let output) =
                Self.helper(helper).run(in: directory, timeout: .seconds(30)),
            let headers = Access.headers(printed: Data(output))
        {
            let name = "ANTHROPIC_CUSTOM_HEADERS"
            let known = ProcessInfo.processInfo.environment[name].flatMap { $0.isEmpty ? nil : $0 }
            setenv(name, [known, headers].compactMap(\.self).joined(separator: "\n"), 1)
        }
    }

    /// A command of the user, which can also be the path of a program. A key can be in it, so it is in the environment
    /// and not among the arguments, where everybody on the Mac could read it.
    fileprivate static func helper(_ command: String) -> Command {
        if command.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: command) { return Command([command]) }
        setenv("LOWBEAM_COMMAND", command, 1)
        return Command(["/bin/sh", "-c", #"eval "$LOWBEAM_COMMAND""#])
    }

    private static var program: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    /// What `claude --version` prints. Nil when it cannot be started.
    private static var claudeVersion: String? {
        let answer = Command(["claude", "--version"]).run(in: "/", timeout: .seconds(20))
        guard case .finished(succeeded: true, let output) = answer else { return nil }
        return String(decoding: output, as: UTF8.self)
    }

    /// What is set up for all projects, and for one of them.
    func setup(in codebase: Codebase?) -> ClaudeSetup {
        ClaudeSetup(claudeFolder: claudeFolder, home: home, project: codebase?.root, version: Self.claudeVersion)
    }

    fileprivate func installer(say: @escaping (String) -> Void) -> Installer {
        Installer(
            isAdministrator: geteuid() == 0, program: URL(filePath: Self.program),
            bin: home.appending(path: ".claude/bin"),
            claudeFolder: claudeFolder,
            company: CompanySettings(claudeFolder: claudeFolder),
            shellFile: (Self.shellFolder ?? home).appending(path: ".zshrc"),
            data: data, caches: cache.folder,
            claudeVersion: { Self.claudeVersion },
            starts: { Command([$0.path, "--version"]).run(in: "/", timeout: .seconds(60)).isSuccess },
            ask: TerminalQuestion.ask, now: Date(), say: say)
    }

    /// Where zsh looks for its files, when that is not the home folder. Only zsh itself knows: ~/.zshenv can say so
    /// without telling any other program.
    private static var shellFolder: URL? {
        let command = Command(["/bin/zsh", "-c", #"print -rn -- $'\0'${ZDOTDIR-}"#])
        guard case .finished(succeeded: true, let output) = command.run(in: "/", timeout: .seconds(20)),
            // Whatever is printed before that comes from somebody else.
            let path = output.split(separator: 0, omittingEmptySubsequences: false).last, !path.isEmpty
        else { return nil }
        return URL(filePath: String(decoding: path, as: UTF8.self))
    }

    fileprivate var choiceEditor: ChoiceEditor {
        ChoiceEditor(
            file: data.appending(path: "config.json"),
            backups: Backups(folder: data.appending(path: "backups"), now: Date()))
    }

    /// The codebase around the directory this program runs in, if there is any code in it.
    var codebase: Codebase? {
        let codebase = Codebase(around: FileManager.default.currentDirectoryPath, home: environment["HOME"])
        return codebase?.hasCode == true ? codebase : nil
    }

    /// Adds what a run in the background has cost to the totals. It was for a session that was started in a folder.
    func recordCost(_ cost: Double, startedIn start: String?) {
        let now = Date()
        ledger.add(
            cost, on: CostLedger.Day(now, calendar: Self.calendar), at: now.timeIntervalSince1970,
            for: account(startedIn: start))
    }

    var activity: ActivityDesk {
        ActivityDesk(
            cache: sessions,
            board: PulseBoard(folder: data.appending(path: "pulses", directoryHint: .isDirectory)),
            requests: DurationLog(file: data.appending(path: "turns/turns.json")),
            commands: DurationLog(file: data.appending(path: "commands/commands.json")),
            calendar: Self.calendar,
            process: RunningProgram.claudeCode,
            ask: { launch(["--history", $0, $1, "\($2)"], in: "/") })
    }

    var git: GitStatusReader {
        GitStatusReader(cache: cache, ask: { launch(["--git", $1.session ?? "", $0, $1.start ?? ""], in: "/") })
    }

    var pullRequests: PullRequestDesk {
        PullRequestDesk(cache: cache, ask: { launch(["--pull-request", $0], in: "/") })
    }

    /// What the page has said counts for weeks, so it cannot be with what is lost after a day.
    var prices: PriceList { PriceList(cache: sessions, ask: { launch(["--prices"], in: "/") }) }

    /// Nil when topics are turned off.
    var topics: TopicDesk? {
        guard configuration.topicModel != nil else { return nil }
        return TopicDesk(
            cache: sessions, ask: { launch(["--topic"] + $0.arguments, in: NSTemporaryDirectory()) },
            isPayerKnown: keyChoice.isDeclined != nil)
    }

    /// Starts this program again and leaves it to itself, below the priority of everything the user is waiting for.
    private func launch(_ arguments: [String], in directory: String) {
        Command(["/usr/bin/nice", "-n", "20", Self.program] + arguments).launch(in: directory)
    }

    /// The days of the user, in the calendar the readings are written in.
    static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()
}

extension StatusLine {
    package static func live() -> StatusLine {
        let installation = Installation()
        let now = Date()
        let today = CostLedger.Day(now, calendar: Installation.calendar)
        return StatusLine(
            environment: installation.environment,
            configuration: installation.configuration,
            theme: installation.settings?.string("theme"),
            asked: RunningProgram.this?.start,
            now: now,
            calendar: Installation.calendar,
            hasTwentyFourHours: ClockSetting(cache: installation.cache).hasTwentyFourHours(now: now),
            autoCompact: {
                AutoCompact(
                    environment: installation.environment,
                    settings: SettingsFiles.inForce(
                        over: installation.settings, startedIn: $0, home: installation.environment["HOME"]))
            },
            workingDirectory: FileManager.default.currentDirectoryPath,
            git: { installation.git.status(of: $0, for: $1, now: now) },
            spending: { installation.ledger.record($0, on: today) },
            account: { installation.account(startedIn: $0.start) },
            nextStep: { installation.desk?.nextStep(for: $0, now: now) },
            upgrade: { installation.upgrades?.step(for: $0, now: now) },
            rememberEffort: { installation.efforts.record($0, of: $1, on: today) },
            subject: { installation.topics?.subject(of: $0, now: now) },
            limits: { input in
                let limits = installation.limits.readings(for: input, now: now) {
                    installation.usage(startedIn: input.start)?.readings(answeredAt: $0, loggedInAt: $1, now: now)
                }
                installation.keyChoice.note(isOnPlan: limits.isOnPlan)
                return limits
            },
            activity: { installation.activity.activity(of: $0, goal: $1, now: now) },
            pullRequestDetails: {
                installation.isOffline
                    ? nil : installation.pullRequests.details(of: $0, in: $1, commit: $2, now: now)
            },
            prices: { installation.isOffline ? [] : installation.prices.prices(now: now) })
    }
}

extension Installer {
    /// `say` tells the user what was done.
    package static func live(say: @escaping (String) -> Void) throws -> Installer {
        let installation = Installation()
        // Claude Code would look for such a folder wherever it is started.
        if let folder = installation.otherClaudeFolder, !folder.hasPrefix("/") { throw Failure.isNoPath(folder) }
        return installation.installer(say: say)
    }
}

extension ChoiceEditor {
    package static func live() -> ChoiceEditor { Installation().choiceEditor }
}

extension HookReceiver {
    package static func live() -> HookReceiver {
        let installation = Installation()
        let desk = installation.configuration.arrangement.shows(.suggestion) ? installation.desk : nil
        return HookReceiver(
            record: installation.activity.record,
            compacted: desk.map { desk in
                { desk.compacted($0, startedIn: installation.environment["CLAUDE_PROJECT_DIR"]) }
            })
    }
}

/// What the status line has done in the background, because it takes longer than anybody waits for a status line.
package enum Errand {
    /// Counts what is in the first part of a conversation.
    package static func readHistory(of session: String, in file: String, before end: String) {
        guard let end = UInt64(end) else { return }
        Installation().activity.readHistory(of: session, in: file, before: end)
    }

    package static func askGit(about directory: String, for session: String, startedIn start: String) {
        Installation().git.update(
            directory, for: SessionReference(session: session, start: start.isEmpty ? nil : start), now: Date.init)
    }

    package static func lookUpPullRequest(at address: String) {
        Installation().pullRequests.update(address, now: Date()) { $0.run(in: "/", timeout: PullRequestDesk.timeout) }
    }

    package static func lookUpUsage(startedIn start: String?) {
        Installation().lookUpUsage(startedIn: start)
    }

    package static func fetchPrices() {
        Installation().prices.update(now: Date())
    }

    /// Becomes the command that the user has set for this, so that Claude Code gets what that prints. It runs where the
    /// session was started, as it would for that. Comes back only when there is none.
    package static func signIn(with helper: String, startedIn start: String?) {
        guard let command = Installation().access(startedIn: start).helpers[helper] else { return }
        if let start { _ = chdir(start) }
        let words = Installation.helper(command).arguments
        var arguments = words.map { strdup($0) } + [nil]
        execv(words[0], &arguments)
    }
}

extension TopicFinder {
    /// Nil when topics are turned off.
    package static func live(for reference: SessionReference) -> TopicFinder? {
        let installation = Installation()
        guard let model = installation.configuration.topicModel, let desk = installation.topics else { return nil }
        return TopicFinder(
            model: model,
            run: { installation.run($0, $1, in: nil, for: reference, timeout: timeout) },
            recordCost: { installation.recordCost($0, startedIn: reference.start) },
            desk: desk)
    }
}

extension StartEffort {
    package static func live() -> StartEffort {
        StartEffort(log: Installation().efforts)
    }
}

extension SessionReference {
    /// What was said in it last, the newest at the end.
    fileprivate var messages: [String] {
        transcript.map { Conversation(endOf: URL(filePath: $0)).messages } ?? []
    }
}

extension SuggestionDesk {
    package static func live() throws -> SuggestionDesk {
        let installation = Installation()
        _ = try installation.readableConfiguration()
        guard let desk = installation.desk else { throw Suggester.Failure.isTurnedOff }
        return desk
    }
}

extension Suggester {
    /// For the codebase around the directory this program runs in or, where there is no code, for what a session is
    /// about.
    package static func live(for reference: SessionReference) throws -> Suggester {
        let installation = Installation()
        guard let model = try installation.readableConfiguration().suggestionModel, let desk = installation.desk else {
            throw Failure.isTurnedOff
        }
        let codebase = installation.codebase
        guard let log = codebase.map(desk.log) ?? reference.session.map(desk.log(ofSession:)) else {
            throw Failure.noCode
        }
        return Suggester(
            codebase: codebase,
            log: log,
            messages: reference.messages,
            rules: UserRules.general(claudeFolder: installation.claudeFolder),
            model: model,
            run: { installation.run($0, $1, in: $2, for: reference, timeout: timeout) },
            recordCost: { installation.recordCost($0, startedIn: reference.start) },
            asked: RunningProgram.this?.start ?? Date())
    }
}

extension UpgradeDesk {
    package static func live() throws -> UpgradeDesk {
        let installation = Installation()
        _ = try installation.readableConfiguration()
        guard let desk = installation.upgrades else {
            throw installation.isOffline ? Failure.isOffline : Failure.isTurnedOff
        }
        return desk
    }
}

extension UpgradeScout {
    /// For the codebase around the directory this program runs in or, where there is no code, for the setup in general.
    package static func live(for reference: SessionReference) throws -> UpgradeScout {
        let installation = Installation()
        guard let model = try installation.readableConfiguration().upgradeModel, let desk = installation.upgrades else {
            throw installation.isOffline ? UpgradeDesk.Failure.isOffline : UpgradeDesk.Failure.isTurnedOff
        }
        let codebase = installation.codebase
        return UpgradeScout(
            codebase: codebase,
            log: codebase.map(desk.log) ?? desk.general,
            settled: installation.settledUpgrades,
            radar: installation.radar,
            setup: { installation.setup(in: codebase) },
            rules: [
                UserRules.general(claudeFolder: installation.claudeFolder),
                UserRules.memory(beside: reference.transcript),
            ].compactMap(\.self),
            messages: reference.messages,
            model: model,
            run: { installation.run($0, $1, in: $2, for: reference, timeout: timeout) },
            recordCost: { installation.recordCost($0, startedIn: reference.start) })
    }
}
