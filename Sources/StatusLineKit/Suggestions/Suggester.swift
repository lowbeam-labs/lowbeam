import Foundation

/// Finds out what is worth building next, by asking Claude Code.
package struct Suggester {
    package enum Failure: String, OwnFailure {
        case notInACodebase = """
            This folder is no project. For folders that hold all kinds of things, such as Downloads, a suggestion comes \
            from what is said in a session there.
            """
        case noCode = """
            There is no code in this folder to suggest something for. In a session, a suggestion comes from what is said.
            """
        case isTurnedOff = """
            Suggestions are turned off. To turn them on, type /lowbeam turn on the ideas in Claude Code, or run \
            ~/.claude/bin/lowbeam --set suggestions sonnet
            """
        case alreadyAsked = "A suggestion is being written right now, or has just been written."
        case noSuggestion = "Claude Code gave no suggestion. To see why, run: claude --print hello"
        case notWords = "What Claude answered is more than one sentence of plain words, so it is not shown."
        case tooLittle = "There is too little to go by yet. Once Claude knows what is going to be built, one follows."
        case noPlace =
            "The folder for suggestions cannot be used: ~/Library/Application Support/lowbeam"
        case hasFailed = """
            The last try to find a suggestion failed, and another one follows by itself. To see what is wrong, run this \
            in the folder of the project: ~/.claude/bin/lowbeam --suggest
            """
        case isAnother = """
            The status line shows another one by now, and that stays. If that is the one that the user means, ask for it \
            first, without "settled".
            """
        case noneYet = """
            There is no suggestion yet. One is written once the line "Build next" is shown in a session here, and there \
            is something to go by.
            """

        package var description: String { rawValue }
    }

    static let timeout: Duration = .seconds(300)

    /// Nil where there is no code: then it is all about what was said.
    var codebase: Codebase?
    var log: SuggestionLog
    /// What was said in the session last, the newest at the end.
    var messages: [String]
    /// What the user wants to be kept in mind in every project.
    var rules: String?
    var model: String
    /// Runs Claude Code with a text as its standard input, in a directory if it matters which.
    var run: (_ run: BackgroundRun, _ input: String, _ directory: String?) -> CommandResult
    var recordCost: (Double) -> Void
    /// When somebody has asked for this. On a Mac that is busy, it can take long until this program has its turn.
    var asked: Date
    var now: () -> Date = Date.init

    /// Adds a new suggestion to the log and returns it. Only one is written at a time: when two sessions
    /// are compacted together, the second one is content with the suggestion of the first.
    package func suggest() throws -> String {
        guard codebase != nil || !messages.isEmpty else { throw Failure.noCode }
        let suggestion = try holdingLog {
            // Another run was asked for at the same time and is done already.
            guard !log.hasNews(since: asked, until: now()) else { throw Failure.alreadyAsked }
            // Every run counts as failed until it is known to be none: one that is cut off must not begin again at
            // once.
            log.recordMiss(.failed, at: now())
            do {
                return try ask()
            } catch Failure.tooLittle {
                log.recordMiss(.tooLittle, at: now())
                throw Failure.tooLittle
            }
        }
        guard let suggestion else { throw Failure.alreadyAsked }
        return suggestion
    }

    private func ask() throws -> String {
        let former = log.sentences
        // What was said only counts until there is a first suggestion: from then on, the code says what it is.
        let messages = codebase == nil || former.isEmpty ? messages : []
        let request = SuggestionRequest.run(model: model, readsFiles: codebase != nil)
        let prompt = SuggestionRequest.prompt(
            readsFiles: codebase != nil, rules: rules, messages: messages, avoiding: former)
        guard case .finished(_, let output) = run(request, prompt, codebase?.root),
            let answer = SuggestionAnswer(json: Data(output))
        else { throw Failure.noSuggestion }
        if let cost = answer.cost { recordCost(cost) }
        guard let suggestion = answer.suggestion else {
            throw answer.isDeclined ? Failure.tooLittle : answer.isRefused ? Failure.notWords : Failure.noSuggestion
        }
        try log.add(suggestion)
        return suggestion
    }

    private func holdingLog(_ body: () throws -> String) throws -> String? {
        do {
            return try FolderLock.holding(log.folder, patience: .milliseconds(200), body)
        } catch let error where !(error is Failure) {
            throw Failure.noPlace
        }
    }
}
