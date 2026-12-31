import Foundation
import Testing

@testable import StatusLineKit

struct SuggesterTests {
    /// Stands in for Claude Code: gives a prepared answer and remembers what it was asked, where, and what was paid.
    private final class FakeClaude {
        var result = CommandResult.timedOut
        private(set) var commands: [Command] = []
        private(set) var inputs: [String] = []
        private(set) var directories: [String?] = []
        var costs: [Double] = []

        func run(_ run: BackgroundRun, input: String, in directory: String?) -> CommandResult {
            commands.append(run.command(program: ""))
            inputs.append(input)
            directories.append(directory)
            return result
        }
    }

    private let claude = FakeClaude()
    private let temporary: TemporaryFolder
    private let suggester: Suggester

    init() throws {
        temporary = try TemporaryFolder()
        suggester = Suggester(
            codebase: Codebase(root: "/code"), log: SuggestionLog(folder: temporary.url.appending(path: "log")),
            messages: ["User: a rain map"], model: "sonnet", run: claude.run,
            recordCost: { [claude] in claude.costs.append($0) }, asked: Date(timeIntervalSince1970: 6),
            now: { Date(timeIntervalSince1970: 7) })
    }

    private func answer(_ suggestion: String, cost: Double) -> CommandResult {
        let json = #"{"total_cost_usd": \#(cost), "structured_output": {"suggestion": "\#(suggestion)"}}"#
        return .finished(succeeded: true, output: Array(json.utf8))
    }

    @Test("A suggestion goes into the log, its cost into the ledger, and the next run hears of it")
    func success() throws {
        claude.result = answer("alerts", cost: 0.11)
        #expect(try suggester.suggest() == "alerts")
        claude.result = answer("reports", cost: 0.12)
        #expect(try suggester.suggest() == "reports")

        #expect(suggester.log.sentences == ["alerts", "reports"])
        #expect(claude.costs == [0.11, 0.12])
        #expect(claude.directories == ["/code", "/code"])
        #expect(claude.inputs.last?.hasSuffix("\n- alerts") == true)
    }

    @Test("What was said in the session counts until there is a first suggestion for the codebase")
    func messages() throws {
        claude.result = answer("alerts", cost: 0.11)
        _ = try suggester.suggest()
        _ = try suggester.suggest()
        #expect(claude.inputs.map { $0.contains("User: a rain map") } == [true, false])
        #expect(claude.commands.allSatisfy { !$0.arguments.contains { $0.contains("rain") } })
    }

    @Test("Without a codebase it is all about what was said, every time, and there is no file to read")
    func withoutCodebase() throws {
        var suggester = suggester
        suggester.codebase = nil
        claude.result = answer("alerts", cost: 0.01)
        _ = try suggester.suggest()
        _ = try suggester.suggest()
        #expect(
            claude.inputs.allSatisfy { $0.contains("Find out from the messages") && $0.contains("User: a rain map") })
        #expect(claude.directories == [nil, nil])
        #expect(claude.commands.allSatisfy { !$0.arguments.contains("Read,Grep,Glob") })
    }

    @Test(
        "A run that fails leaves the last suggestion in place",
        arguments: [.timedOut, .notStarted, .finished(succeeded: false, output: [])] as [CommandResult])
    func failure(result: CommandResult) throws {
        claude.result = answer("alerts", cost: 0.11)
        _ = try suggester.suggest()
        claude.result = result

        #expect(throws: Suggester.Failure.noSuggestion) { try suggester.suggest() }
        #expect(suggester.log.sentences == ["alerts"])
        #expect(suggester.log.miss == .init(reason: .failed, at: Date(timeIntervalSince1970: 7)))
        #expect(claude.costs == [0.11])
    }

    @Test("In a project that was just created there is nothing to suggest yet, and that is said")
    func tooLittle() {
        claude.result = answer("", cost: 0.02)
        #expect(throws: Suggester.Failure.tooLittle) { try suggester.suggest() }
        #expect(suggester.log.sentences.isEmpty)
        #expect(suggester.log.miss == .init(reason: .tooLittle, at: Date(timeIntervalSince1970: 7)))
        #expect(claude.costs == [0.02])
    }

    @Test("Without code and without a word nobody is asked, and it is said why there is nothing")
    func nothingToGoBy() {
        var suggester = suggester
        suggester.codebase = nil
        suggester.messages = []
        #expect(throws: Suggester.Failure.noCode) { try suggester.suggest() }
        #expect(claude.commands.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: suggester.log.folder.path))
    }

    @Test("Without a place for it no suggestion is asked for, because its cost would be for nothing")
    func noPlace() {
        var suggester = suggester
        suggester.log = SuggestionLog(folder: URL(filePath: "/dev/null/logs"))
        #expect(throws: Suggester.Failure.noPlace) { try suggester.suggest() }
        #expect(claude.commands.isEmpty)
    }

    @Test("An answer that is no plain sentence is paid for, not shown, and counts as a failure")
    func notWords() {
        let answer = #"{"structured_output": {"suggestion": "run a && b"}, "total_cost_usd": 0.1}"#
        claude.result = .finished(succeeded: true, output: Array(answer.utf8))
        #expect(throws: Suggester.Failure.notWords) { try suggester.suggest() }
        #expect(claude.costs == [0.1])
        #expect(suggester.log.miss?.reason == .failed && suggester.log.sentences.isEmpty)
    }

    @Test func aRunThatUsesUpItsBudgetIsPaidForAllTheSame() {
        claude.result = .finished(succeeded: false, output: Array(#"{"total_cost_usd": 0.51}"#.utf8))
        #expect(throws: Suggester.Failure.noSuggestion) { try suggester.suggest() }
        #expect(claude.costs == [0.51])
    }

    @Test("Whoever has its turn only when another run is done asks nobody, whatever came of that")
    func late() throws {
        var suggester = suggester
        let time = { Date(timeIntervalSince1970: $0) }
        for (word, asked, now, isLate) in [
            (10, 9, 11, true), (10, 10, 11, false), (10, 11, 12, false),
            // All of it within one second.
            (10.5, 10.25, 10.75, true),
            // The clock was set back in the meantime.
            (10, 8, 9, false),
        ] as [(TimeInterval, TimeInterval, TimeInterval, Bool)] {
            try? FileManager.default.removeItem(at: suggester.log.folder)
            (suggester.asked, suggester.now) = (time(asked), { time(now) })
            for isMiss in [true, false] {
                if isMiss {
                    try FileManager.default.createDirectory(at: suggester.log.folder, withIntermediateDirectories: true)
                    suggester.log.recordMiss(.failed, at: time(word))
                } else {
                    try suggester.log.add("alerts")
                    let file = suggester.log.folder.appending(path: "suggestions.txt")
                    try FileManager.default.setAttributes([.modificationDate: time(word)], ofItemAtPath: file.path)
                }
                let count = claude.commands.count
                let failure = isLate ? Suggester.Failure.alreadyAsked : .noSuggestion
                #expect(throws: failure) { try suggester.suggest() }
                #expect(claude.commands.count == count + (isLate ? 0 : 1))
            }
        }
    }

    @Test("While one suggestion is being written, nobody asks for another")
    func onlyOneAtATime() throws {
        _ = try FolderLock.holding(suggester.log.folder, attempts: 1) {
            #expect(throws: Suggester.Failure.alreadyAsked) { try suggester.suggest() }
        }
        #expect(claude.commands.isEmpty)
    }
}
