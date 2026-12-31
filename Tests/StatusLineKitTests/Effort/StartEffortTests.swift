import Foundation
import Testing

@testable import StatusLineKit

struct StartEffortTests {
    private let temporary: TemporaryFolder
    private let start: StartEffort

    init() throws {
        temporary = try TemporaryFolder()
        start = StartEffort(log: EffortLog(cache: Cache(folder: temporary.url)))
        start.log.record("medium", of: "known", on: CostLedger.Day(rawValue: 20_261_221))
    }

    @Test(
        "A new session starts at the highest level",
        arguments: [[], ["--session-id", "known"]])
    func newSession(arguments: [String]) {
        #expect(start.level(for: arguments) == "max")
    }

    @Test(
        "A session that is resumed by its id goes on at the level it had",
        arguments: [
            ["--resume", "known"], ["-r", "known"], ["--resume=known"], ["-rknown"],
            ["--model", "opus", "--resume", "known", "go on"], ["--resume", "known", "--", "--effort", "low"],
            // What Claude Code prints at the end of a session, with the level it was started with.
            ["--effort", "max", "--resume", "known"],
        ])
    func resumedSession(arguments: [String]) {
        #expect(start.level(for: arguments) == "medium")
    }

    @Test(
        "A level that is typed counts, also behind the name of a session",
        arguments: [
            ["--effort", "low"], ["--effort=low", "fix the bug"], ["--effort", "max", "--effort", "low"],
            ["--resume", "known", "--effort", "low"], ["--effort", "max", "--resume=known", "--effort=low"],
            ["--effort", "low", "--resume", "other"],
        ])
    func typedLevel(arguments: [String]) {
        #expect(start.level(for: arguments) == "low")
    }

    @Test(
        "Where nobody knows the session or its level, it is the highest one",
        arguments: [["--resume"], ["--resume", "other"], ["--effort"], ["--effort="], ["--", "--resume", "known"]])
    func unknownSession(arguments: [String]) {
        #expect(start.level(for: arguments) == "max")
    }
}
