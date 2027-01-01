import Foundation
import Testing

@testable import StatusLineKit

struct UpgradeDeskTests {
    /// Remembers who was sent to look for what.
    private final class Asked {
        var requests: [String] = []
        /// Where their sessions were started.
        var starts: [String?] = []
    }

    private let temporary: TemporaryFolder
    private let desk: UpgradeDesk
    private let asked = Asked()

    init() throws {
        temporary = try TemporaryFolder()
        desk = UpgradeDesk(
            folder: temporary.url.appending(path: "upgrades"),
            general: UpgradeLog(folder: temporary.url.appending(path: "setup")),
            settled: SettledUpgrades(folder: temporary.url.appending(path: "setup")),
            home: temporary.url.appending(path: "home").path,
            cache: Cache(folder: temporary.url.appending(path: "cache")),
            process: 7,
            ask: { [asked] codebase, reference in
                let name = codebase.map { URL(filePath: $0.root).lastPathComponent } ?? "-"
                asked.requests.append("\(name) \(reference.session ?? "-") \(reference.transcript ?? "-")")
                asked.starts.append(reference.start)
            })
        for folder in ["code/.git", "other/.git", "home/Downloads", "setup", "letters"] {
            try FileManager.default.createDirectory(
                at: temporary.url.appending(path: folder), withIntermediateDirectories: true)
        }
    }

    private func path(_ folder: String) -> String { temporary.url.appending(path: folder).path }

    private func time(_ hour: Double) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + hour * 3600) }

    private func look(
        _ session: String? = "a", in folder: String = "code", hour: Double = 0, tokens: Int = 0,
        desk: UpgradeDesk? = nil
    ) throws -> UpgradeStep {
        let id = session.map { #""session_id": "\#($0)", "transcript_path": "/\#($0).jsonl","# } ?? ""
        let json = """
            {
              \(id) "workspace": {"current_dir": "\(path(folder))", "project_dir": "\(path(folder))"},
              "context_window": {"total_input_tokens": \(tokens)}
            }
            """
        return (desk ?? self.desk).step(for: try #require(StatusInput(json: Data(json.utf8))), now: time(hour))
    }

    private func log(_ folder: String = "code") throws -> UpgradeLog {
        let log = desk.log(of: try #require(Codebase(around: path(folder), home: nil)))
        try FileManager.default.createDirectory(at: log.folder, withIntermediateDirectories: true)
        return log
    }

    @Test("Nobody looks before it is clear who pays for it")
    func unknownPayer() throws {
        var desk = desk
        desk.isPayerKnown = false
        let input = try #require(
            StatusInput(json: Data(#"{"session_id": "a", "workspace": {"current_dir": "\#(path("code"))"}}"#.utf8)))
        #expect(desk.step(for: input, now: time(0)) == .postponed)
        #expect(asked.requests.isEmpty)
        desk.isPayerKnown = true
        #expect(desk.step(for: input, now: time(0)) == .awaited)
        #expect(asked.requests.count == 1)
    }

    @Test("As long as nobody uses a session nobody looks for it again, however many windows have it open")
    func idleWindows() throws {
        var second = desk
        second.process = 8
        for step in 0..<9 {
            // The other window goes on from an earlier moment.
            _ = try look(hour: Double(step) * 7, tokens: 900)
            _ = try look(hour: Double(step) * 7 + 0.1, tokens: 500, desk: second)
            try log().end(at: time(Double(step) * 7 + 0.2), with: .number(step), seen: [])
        }
        #expect(asked.requests.count == 2)
    }

    @Test("Somebody looks as soon as a project is opened, and the line says so until there is a find")
    func opening() throws {
        #expect(try look() == .awaited)
        #expect(asked.requests == ["code a /a.jsonl"])
        #expect(asked.starts == [path("code")])
        #expect(try look(hour: 0.005) == .awaited)
        try log().end(at: time(0.01), with: .number(1), seen: [])
        #expect(try look(hour: 0.02) == .find(.number(1)))
        #expect(try look("b", hour: 1, tokens: 9) == .find(.number(1)))
        #expect(asked.requests.count == 1)
    }

    @Test("After six hours somebody looks again, in a session that is opened or goes on, and the find stays meanwhile")
    func rhythm() throws {
        _ = try look()
        try log().end(at: time(0), with: .number(1), seen: [])
        #expect(try look(hour: 5.9, tokens: 9) == .find(.number(1)))
        #expect(try look(hour: 7) == .find(.number(1)))
        #expect(asked.requests.count == 1)
        #expect(try look(hour: 7, tokens: 9) == .find(.number(1)))
        #expect(asked.requests.count == 2)
        #expect(try look("b", hour: 7.1) == .find(.number(1)))
        #expect(asked.requests == ["code a /a.jsonl", "code a /a.jsonl", "code b /b.jsonl"])
    }

    @Test("While somebody looks, nobody else does")
    func beingWritten() throws {
        let step = try FolderLock.holding(log().folder) { try look() }
        #expect(step == .awaited)
        #expect(asked.requests.isEmpty)
    }

    @Test("A look that failed is said where there is no find, and tried again when it is time")
    func failure() throws {
        try log().begin(at: time(0))
        #expect(try look(hour: 0.4) == .failed)
        #expect(asked.requests.isEmpty)
        #expect(try look(hour: 0.5, tokens: 9) == .awaited)
        #expect(asked.requests.count == 1)
    }

    @Test("A find that is settled makes room for the next one as soon as the session goes on")
    func settling() throws {
        _ = try look()
        try log().end(at: time(0), with: .number(1), seen: [])
        _ = try look(hour: 1, tokens: 9)
        #expect(try desk.settle("a", in: "/", now: time(1)).hasSuffix("looks for the next one."))
        #expect(try look(hour: 1.1, tokens: 10) == .awaited)
        #expect(asked.requests.count == 2)
        #expect(throws: UpgradeDesk.Failure.noneYet) { try desk.settle("a", in: "/", now: time(1)) }
    }

    @Test("Whoever settles something means what they were told about, also when another find is shown by now")
    func settlingWhatWasExplained() throws {
        try desk.general.end(at: time(0), with: .number(5), seen: [])
        #expect(try look() == .find(.number(5)))
        #expect(try desk.report(of: "a", in: "/", now: time(0)).hasPrefix("AI upgrade: thing5 helps"))
        try log().end(at: time(0.1), with: .number(1), seen: [])
        #expect(try look(hour: 0.2) == .find(.number(1)))

        #expect(try desk.settle("a", in: "/", now: time(0.3)).hasSuffix("shows another one by now."))
        #expect(try look(hour: 0.4) == .find(.number(1)))
        #expect(desk.general.current(at: time(0.4)) == nil)
        #expect(throws: UpgradeDesk.Failure.isSettled) { try desk.settle("a", in: "/", now: time(0.5)) }

        // The next report is about what is shown then.
        _ = try desk.report(of: "a", in: "/", now: time(0.6))
        #expect(try desk.settle("a", in: "/", now: time(0.7)).hasSuffix("looks for the next one."))
        #expect(try log().current(at: time(0.7)) == nil)
    }

    @Test("Whoever was told that there is none does not mean the one that is there by now")
    func settlingNone() throws {
        #expect(throws: UpgradeDesk.Failure.noneYet) { try desk.report(of: "a", in: path("code"), now: time(0)) }
        try log().end(at: time(0), with: .number(1), seen: [])
        #expect(throws: UpgradeDesk.Failure.isAnother) { try desk.settle("a", in: path("code"), now: time(0)) }
        #expect(try look() == .find(.number(1)))
        // Another session has not asked for any, so it means the one that it shows.
        _ = try desk.settle("b", in: path("code"), now: time(0))
        #expect(try log().current(at: time(0)) == nil)
    }

    @Test("What was settled in one project is gone from every other one")
    func settledElsewhere() throws {
        for folder in ["code", "other"] { try log(folder).end(at: time(0), with: .number(1), seen: []) }
        _ = try look()
        _ = try desk.settle("a", in: "/", now: time(0))
        #expect(try look("b", in: "other", hour: 0.1) == .awaited)
        #expect(asked.requests == ["other b /b.jsonl"])
        #expect(desk.settled.entries == [.init(id: UpgradeLog.Find.number(1).item.id, text: "thing1 helps")])
    }

    @Test("Without a project it is about the setup in general, which stands in for projects that have none")
    func general() throws {
        #expect(try look(in: "home/Downloads") == .awaited)
        #expect(asked.requests == ["- a /a.jsonl"])
        try desk.general.end(at: time(0), with: .number(5), seen: [])
        #expect(try look(in: "home/Downloads", hour: 1) == .find(.number(5)))
        #expect(try look("b") == .find(.number(5)))
        #expect(asked.requests == ["- a /a.jsonl", "code b /b.jsonl"])
        try log().end(at: time(0), with: .number(1), seen: [])
        #expect(try look("b", hour: 1) == .find(.number(1)))
    }

    @Test("Where nothing says that there is code, nobody is sent again at every message")
    func unmarkedFolder() throws {
        #expect(try look(in: "letters") == .awaited)
        try desk.general.end(at: time(0.01), with: .number(5), seen: [])
        let steps = try (1...5).map { try look(in: "letters", hour: Double($0), tokens: $0) }
        #expect(steps.allSatisfy { $0 == .find(.number(5)) })
        #expect(asked.requests.count == 1)
        _ = try look(in: "letters", hour: 6.1, tokens: 7)
        #expect(asked.requests == ["letters a /a.jsonl", "letters a /a.jsonl"])
    }

    @Test("A session that goes through many projects waits before it sends somebody again")
    func pause() throws {
        _ = try look()
        #expect(try look(in: "other", hour: 0.1) == .postponed)
        #expect(try look(in: "other", hour: 0.2) == .awaited)
    }

    @Test(
        "Whoever does not come back has failed, and nobody is sent again at the next refresh",
        arguments: ["code", "home"])
    func lost(folder: String) throws {
        #expect(try look(nil, in: folder) == .postponed)
        #expect(try look(in: folder) == .awaited)
        #expect(try look(in: folder, hour: 0.1) == .failed)
        #expect(asked.requests.count == 1)
    }

    @Test(
        "Whoever asks for the first one while it is being looked for gets it as soon as it is there",
        .timeLimit(.minutes(1)))
    func waiting() throws {
        let log = try log()
        // Longer than anything else can be ahead of the clock.
        let (start, end) = (time(0), time(0.05))
        var find = UpgradeLog.Find.number(1)
        find.at = end
        let (isHeld, isAwaited) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        Thread { [find] in
            _ = try? FolderLock.holding(log.folder) {
                isHeld.signal()
                isAwaited.wait()
                try log.end(at: end, with: find, seen: [])
            }
        }.start()
        isHeld.wait()
        #expect(throws: UpgradeDesk.Failure.isLooking) {
            try desk.report(of: "a", in: path("code"), now: start, patience: .milliseconds(2))
        }
        var now = start
        let report = try desk.report(of: "a", in: path("code"), now: now, patience: .seconds(50)) {
            now = end
            isAwaited.signal()
        }
        #expect(report.hasPrefix("AI upgrade: thing1 helps"))
        // While somebody looks for the next one, there is one.
        let same = try FolderLock.holding(log.folder, patience: .seconds(10)) {
            try desk.report(of: "a", in: path("code"), now: end, patience: .seconds(50)) {
                Issue.record("Nobody has to wait.")
            }
        }
        #expect(same == report)
    }

    @Test(
        "Whoever asks for one that was asked for only just now waits until that has come to nothing",
        .timeLimit(.minutes(1)))
    func waitingForRequest() throws {
        #expect(try look() == .awaited)
        let log = try log()
        let isAwaited = DispatchSemaphore(value: 0)
        Thread {
            isAwaited.wait()
            try? log.begin(at: Date(timeIntervalSince1970: 1_700_000_001))
        }.start()
        let duration = SuspendingClock().measure {
            #expect(throws: UpgradeDesk.Failure.hasFailed) {
                try desk.report(of: "a", in: path("code"), now: time(0), patience: .seconds(50)) { isAwaited.signal() }
            }
        }
        #expect(duration < .seconds(25))
        // When nobody has begun to look by now, nobody will.
        _ = try look("b", in: "other", hour: 1)
        #expect(throws: UpgradeDesk.Failure.noneYet) {
            try desk.report(of: "b", in: path("other"), now: time(1.01), patience: .seconds(50)) {
                Issue.record("There is nothing to wait for.")
            }
        }
    }

    @Test("What is known about a find can be read, for the session that shows it or for a directory")
    func report() throws {
        #expect(throws: UpgradeDesk.Failure.noneYet) { try desk.report(of: "a", in: path("code"), now: time(0)) }
        try log().begin(at: time(0))
        #expect(throws: UpgradeDesk.Failure.hasFailed) { try desk.report(of: "a", in: path("code"), now: time(0)) }
        _ = try FolderLock.holding(log().folder) {
            #expect(throws: UpgradeDesk.Failure.isLooking) { try desk.report(of: "a", in: path("code"), now: time(0)) }
        }
        var find = UpgradeLog.Find.number(1)
        find.item = RadarItem(
            kind: .plugin, source: "Anthropic's plugin marketplace", name: "thing1", text: "thing1: one",
            link: "https://a.b",
            date: Date(timeIntervalSince1970: 1_797_888_342), installs: 118_419)
        try log().end(at: time(0), with: find, seen: [])
        let expected = """
            AI upgrade: thing1 helps
            Why here: because
            Proof, from Anthropic's plugin marketplace, 2026-12-21, 118,419 installs: thing1: one
            Page: https://a.b
            Plugin: thing1@claude-plugins-official
            """
        #expect(try desk.report(of: nil, in: path("code"), now: time(0)) == expected)
        _ = try look()
        #expect(try desk.report(of: "a", in: "/", now: time(0)) == expected)

        try desk.general.end(at: time(0), with: .number(5), seen: [])
        #expect(try desk.report(of: nil, in: path("other"), now: time(0)).hasPrefix("AI upgrade: thing5 helps"))
        #expect(
            try desk.report(of: nil, in: "/", now: time(0))
                == "AI upgrade: thing5 helps\nWhy here: because\nProof, from Notes: thing5 is here")
    }
}
