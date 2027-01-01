import Foundation
import Testing

@testable import StatusLineKit

struct SuggestionDeskTests {
    /// Remembers what a suggestion was asked for.
    private final class Asked {
        /// The last part of the path of the codebase, or "-" where there was none, and the session.
        var requests: [String] = []
        /// Where their sessions were started.
        var starts: [String?] = []
    }

    private let temporary: TemporaryFolder
    private let desk: SuggestionDesk
    private let asked = Asked()

    /// Has a repository, a folder with scripts that nothing marks, and a home folder.
    init() throws {
        temporary = try TemporaryFolder()
        desk = SuggestionDesk(
            folder: temporary.url.appending(path: "logs"),
            home: temporary.url.appending(path: "home").path,
            cache: Cache(folder: temporary.url.appending(path: "cache")),
            process: 7,
            ask: { [asked] codebase, reference in
                let name = codebase.map { URL(filePath: $0.root).lastPathComponent } ?? "-"
                asked.requests.append(
                    "\(name) \(reference.session ?? "-")" + (reference.transcript.map { " " + $0 } ?? ""))
                asked.starts.append(reference.start)
            })
        for folder in ["code/.git", "other/.git", "third/.git", "scripts/daily", "home/Downloads"] {
            try FileManager.default.createDirectory(
                at: temporary.url.appending(path: folder), withIntermediateDirectories: true)
        }
    }

    /// What a session shows at a minute of its life. Before its first answer it has no tokens.
    private func look(
        _ session: String? = "a", in folder: String = "code", minute: Double = 0, tokens: Int = 0,
        transcript: String? = nil
    ) throws -> NextStep {
        let id =
            session.map { #""session_id": "\#($0)", "transcript_path": "\#(transcript ?? "/\($0).jsonl")","# } ?? ""
        let json = """
            {
              \(id) "context_window": {"total_input_tokens": \(tokens)},
              "workspace": {"current_dir": "\(path(folder))", "project_dir": "\(path(folder))"}
            }
            """
        let input = try #require(StatusInput(json: Data(json.utf8)))
        return desk.nextStep(for: input, now: time(minute))
    }

    private func path(_ folder: String) -> String { temporary.url.appending(path: folder).path }

    private func time(_ minute: Double) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + minute * 60) }

    private func log(_ folder: String = "code") throws -> SuggestionLog {
        try prepared(desk.log(of: #require(Codebase(around: path(folder), startedIn: path(folder), home: nil))))
    }

    /// A run has created the folder.
    private func prepared(_ log: SuggestionLog) throws -> SuggestionLog {
        try FileManager.default.createDirectory(at: log.folder, withIntermediateDirectories: true)
        return log
    }

    // MARK: A codebase

    @Test("A codebase without a suggestion gets one as soon as it is opened, and the line says so until it is there")
    func opening() throws {
        #expect(try look() == .awaited)
        #expect(try look(minute: 0.4) == .awaited)
        #expect(asked.requests == ["code a /a.jsonl"])
        #expect(asked.starts == [path("code")])

        try log().add("alerts")
        #expect(try look(minute: 0.5) == .suggestion("alerts"))
        #expect(try look("b", minute: 1, tokens: 9) == .suggestion("alerts"))
        #expect(asked.requests.count == 1)
        // Every codebase has its own.
        #expect(try look("b", in: "other", minute: 1) == .awaited)
    }

    @Test("While one is being written the line says so, whoever has asked for it, and nobody else asks")
    func beingWritten() throws {
        let steps = try FolderLock.holding(log().folder) {
            [try look(minute: 3), try look("b", minute: 9, tokens: 9)]
        }
        #expect(steps == [.awaited, .awaited])
        #expect(asked.requests.isEmpty)
    }

    @Test("A project that was just created waits for the first answer, and then the conversation says what it is about")
    func newProject() throws {
        _ = try look()
        try log().recordMiss(.tooLittle, at: time(0.1))
        #expect(try look(minute: 0.2) == .open)
        #expect(try look(minute: 200) == .open)
        #expect(asked.requests.count == 1)

        #expect(try look(minute: 201, tokens: 9) == .awaited)
        #expect(asked.requests.count == 2)
    }

    @Test("The first message is enough: its answer can take minutes")
    func firstMessage() throws {
        let transcript = path("talk.jsonl")
        #expect(try look(in: "home", transcript: transcript) == .open)
        try Data(#"{"type": "user", "message": {"content": "a rain map"}}"#.utf8).write(
            to: URL(filePath: transcript))
        #expect(try look(in: "home", minute: 1, transcript: transcript) == .awaited)
        #expect(try look(in: "home", minute: 2, transcript: transcript) == .failed)
        #expect(asked.requests == ["- a \(transcript)"])
    }

    @Test(
        "Where the first messages say too little, it is asked for again as the conversation goes on, and never without")
    func eagerness() throws {
        try log().recordMiss(.tooLittle, at: time(0))
        let steps = [(0, 9), (0.9, 10), (1, 9), (1, 10), (2.9, 11), (3, 11), (6.9, 12), (7, 12)]
        let counts = try steps.map { minute, tokens in
            if try look(minute: minute, tokens: tokens) == .awaited {
                try log().recordMiss(.tooLittle, at: time(minute))
            }
            return asked.requests.count
        }
        #expect(counts == [1, 1, 1, 2, 2, 3, 3, 4])
    }

    @Test("After a run that failed it takes half an hour, and then twice as long each time")
    func patience() throws {
        let minutes = [0.0, 1, 29, 30, 89, 90, 209, 210]
        let counts = try minutes.enumerated().map { index, minute in
            if try look(minute: minute, tokens: 9 + index) == .awaited {
                try log().recordMiss(.failed, at: time(minute))
            }
            #expect(try look(minute: minute, tokens: 9 + index) == .failed)
            return asked.requests.count
        }
        #expect(counts == [1, 1, 1, 2, 2, 3, 3, 4])
    }

    @Test("A failure waits for as long as failures do, however often the session has asked before")
    func failureAfterManyTries() throws {
        // Too little to go by, again and again: each time the session waits twice as long.
        var minute = 0.0
        for tokens in 1...10 {
            _ = try look(minute: minute, tokens: tokens)
            try log().recordMiss(.tooLittle, at: time(minute))
            minute += pow(2, Double(tokens)) + 1
        }
        let count = asked.requests.count
        #expect(count == 10)
        _ = try look(minute: minute, tokens: 11)
        try log().recordMiss(.failed, at: time(minute))
        #expect(asked.requests.count == 11)
        _ = try look(minute: minute + 29, tokens: 12)
        #expect(asked.requests.count == 11)
        _ = try look(minute: minute + 31, tokens: 13)
        #expect(asked.requests.count == 12)
    }

    @Test("What has failed in one session costs the same in every other one, so all of them wait")
    func failureOfAll() throws {
        try log().recordMiss(.failed, at: time(0))
        for (minute, session) in zip([1.0, 5, 12, 29], ["b", "c", "d", "e"]) {
            #expect(try look(session, minute: minute) == .failed)
            #expect(try look(session, minute: minute + 0.5, tokens: 9) == .failed)
        }
        #expect(asked.requests.isEmpty)
        #expect(try look("b", minute: 30, tokens: 10) == .awaited)
        try log().recordMiss(.failed, at: time(30))
        #expect(try look("c", minute: 89, tokens: 10) == .failed)
        #expect(asked.requests == ["code b /b.jsonl"])
    }

    @Test("A run that ends without a word has failed, too")
    func suddenEnd() throws {
        _ = try look()
        #expect(try look(minute: 0.6) == .failed)
        #expect(asked.requests.count == 1)
    }

    @Test("What one session has found out, no other one pays for again when it is opened")
    func recentMiss() throws {
        try log().recordMiss(.tooLittle, at: time(0))
        #expect(try look(minute: 29) == .open)
        #expect(asked.requests.isEmpty)
        #expect(try look("b", minute: 30) == .awaited)
        #expect(asked.requests == ["code b /b.jsonl"])
    }

    @Test("Every compaction asks for another one, and the last one is shown until it is there")
    func compaction() throws {
        try log().add("alerts")
        try compact(in: "code")
        #expect(asked.requests == ["code a /a.jsonl"])
        #expect(try look(tokens: 9) == .suggestion("alerts"))
        try log().add("reports")
        #expect(try look(tokens: 9) == .suggestion("reports"))
    }

    @Test(
        "After a run that failed, a compaction waits like everybody else, and does not make the wait longer",
        arguments: [false, true])
    func compactionAfterFailure(hasSuggestion: Bool) throws {
        if hasSuggestion { try log().add("alerts") }
        try log().recordMiss(.failed, at: time(0))
        for minute in [1.0, 10, 29] { try compact(in: "code", at: time(minute)) }
        #expect(asked.requests.isEmpty)
        #expect(try log().miss?.count == 1)
        try compact(in: "code", at: time(30))
        #expect(asked.requests == ["code a /a.jsonl"])
    }

    private func compact(
        in folder: String, startedIn start: String? = nil, _ others: String = "", at now: Date = Date()
    ) throws {
        let message = """
            {
              "hook_event_name": "PostCompact", "cwd": "\(path(folder))", "session_id": "a",
              "transcript_path": "/a.jsonl"\(others)
            }
            """
        desk.compacted(try #require(HookEvent(json: Data(message.utf8))), startedIn: start.map(path), now: now)
    }

    @Test("The compaction of a subagent or without a place asks for nothing, and one without a project for the session")
    func otherCompactions() throws {
        try compact(in: "code", #", "agent_id": "agent-1""#)
        let nowhere = #"{"hook_event_name": "PostCompact", "session_id": "a"}"#
        desk.compacted(try #require(HookEvent(json: Data(nowhere.utf8))), startedIn: nil)
        #expect(asked.requests.isEmpty)
        try compact(in: "home")
        try compact(in: "scripts/daily", startedIn: "scripts")
        #expect(asked.requests == ["- a /a.jsonl", "scripts a /a.jsonl"])
        #expect(asked.starts == [nil, path("scripts")])
    }

    @Test("Nobody writes anything before it is clear who pays for it, but what is there is shown")
    func unknownPayer() throws {
        var desk = desk
        desk.isPayerKnown = false
        let input = try #require(
            StatusInput(json: Data(#"{"session_id": "a", "workspace": {"current_dir": "\#(path("code"))"}}"#.utf8)))
        #expect(desk.nextStep(for: input, now: time(0)) == .postponed)
        let compaction = try #require(
            HookEvent(
                json: Data(#"{"hook_event_name": "PostCompact", "cwd": "\#(path("code"))", "session_id": "a"}"#.utf8)))
        desk.compacted(compaction, startedIn: nil, now: time(0))
        #expect(asked.requests.isEmpty)
        desk.isPayerKnown = true
        desk.compacted(compaction, startedIn: nil, now: time(0))
        #expect(asked.requests == ["code a"])
        try log().add("alerts")
        #expect(desk.nextStep(for: input, now: time(1)) == .suggestion("alerts"))
    }

    // MARK: No codebase

    @Test("In a folder of all kinds of things, the first answer says what the session is about, and nothing before it")
    func homeFolder() throws {
        #expect(try look(in: "home") == .open)
        #expect(try look(in: "home/Downloads", minute: 500) == .open)
        #expect(asked.requests.isEmpty)

        #expect(try look(in: "home", minute: 501, tokens: 9) == .awaited)
        #expect(asked.requests == ["- a /a.jsonl"])
        try prepared(desk.log(ofSession: "a")).add("previews")
        #expect(try look(in: "home", minute: 502, tokens: 9) == .suggestion("previews"))
        #expect(try look(in: "home", minute: 900, tokens: 99) == .suggestion("previews"))
        #expect(asked.requests.count == 1)
        #expect(try look("b", in: "home", minute: 502) == .open)
    }

    @Test("In a folder that nothing marks, an idea is announced once it is known that there is something to go by")
    func unmarkedFolder() throws {
        #expect(try look(in: "scripts") == .open)
        #expect(asked.requests == ["scripts a /a.jsonl"])
        #expect(try look(in: "scripts", minute: 1) == .open)
        let step = try FolderLock.holding(log("scripts").folder) { try look(in: "scripts", minute: 1) }
        #expect(step == .awaited)

        #expect(try look(in: "scripts", minute: 1, tokens: 9) == .awaited)
        #expect(asked.requests.count == 2)
    }

    @Test("As long as a codebase has none, the one for what the session is about stands in for it")
    func standIn() throws {
        try prepared(desk.log(ofSession: "a")).add("previews")
        #expect(try look(tokens: 9) == .suggestion("previews"))
        #expect(asked.requests == ["code a /a.jsonl"])
        try log().add("alerts")
        #expect(try look(tokens: 9) == .suggestion("alerts"))
    }

    // MARK: All of them

    @Test("A session that goes through many codebases asks for one of them in ten minutes, and says that others follow")
    func manyCodebases() throws {
        _ = try look()
        #expect(try look(in: "other", minute: 5) == .postponed)
        #expect(try look(in: "third", minute: 9.9) == .postponed)
        #expect(try look(in: "third", minute: 10) == .awaited)
        #expect(asked.requests == ["code a /a.jsonl", "third a /a.jsonl"])
    }

    @Test("Without a session, nothing is asked for")
    func withoutSession() throws {
        #expect(try look(nil, tokens: 9) == .open)
        #expect(asked.requests.isEmpty)
    }

    @Test("Where nothing can be remembered, nothing is asked for: it would be asked for again at every refresh")
    func unwritableCache() throws {
        var desk = desk
        desk.cache = Cache(folder: URL(filePath: "/dev/null/cache"))
        let code = path("code")
        let json = #"{"session_id": "a", "cwd": "\#(code)", "context_window": {"total_input_tokens": 9}}"#
        #expect(desk.nextStep(for: try #require(StatusInput(json: Data(json.utf8))), now: time(0)) == .open)
        #expect(asked.requests.isEmpty)
    }

    @Test("A clock that was set back does not keep a session waiting")
    func clockSetBack() throws {
        _ = try look(minute: 100, tokens: 9)
        _ = try look(minute: 0, tokens: 10)
        #expect(asked.requests.count == 2)
    }

    @Test("What a session shows is found by its name, wherever that is asked for, or else it is said why there is none")
    func newest() throws {
        let code = path("code")
        #expect(throws: Suggester.Failure.noneYet) { try desk.newest(of: nil, in: code) }
        #expect(throws: Suggester.Failure.notInACodebase) { try desk.newest(of: nil, in: "/") }
        #expect(throws: Suggester.Failure.noneYet) { try desk.newest(of: "a", in: "/") }

        _ = try look()
        let held = try log().folder
        _ = try FolderLock.holding(held) {
            #expect(throws: Suggester.Failure.alreadyAsked) { try desk.newest(of: "a", in: "/") }
        }
        try FileManager.default.createDirectory(at: held, withIntermediateDirectories: true)
        try log().recordMiss(.failed, at: time(0))
        #expect(throws: Suggester.Failure.hasFailed) { try desk.newest(of: "a", in: "/") }
        try log().add("alerts")
        try prepared(desk.log(ofSession: "b")).add("previews")
        #expect(try desk.newest(of: "a", in: "/") == "alerts")
        #expect(try desk.newest(of: nil, in: code + "/.git") == "alerts")
        _ = try look("b", in: "home")
        #expect(try desk.newest(of: "b", in: "/") == "previews")
    }

    @Test("One that is built or not wanted makes room, and whoever comes first asks for the next one at once")
    func settling() throws {
        #expect(throws: Suggester.Failure.noneYet) { try desk.settle("a", in: path("code"), now: time(0)) }
        _ = try look(tokens: 9)
        try log().add("alerts")
        #expect(try desk.newest(of: "a", in: "/") == "alerts")
        #expect(try look("b", minute: 1, tokens: 9) == .suggestion("alerts"))
        try desk.settle("a", in: "/", now: time(2))
        #expect(try look("b", minute: 2.1, tokens: 9) == .awaited)
        #expect(asked.requests == ["code a /a.jsonl", "code b /b.jsonl"])
        // Nobody has to say anything new for that, and nobody asks twice.
        #expect(try look(minute: 2.2, tokens: 9) == .awaited)
        #expect(try look(minute: 3, tokens: 9) != .suggestion("alerts"))
        #expect(try look("b", minute: 3, tokens: 9) != .suggestion("alerts"))
        #expect(asked.requests == ["code a /a.jsonl", "code b /b.jsonl", "code a /a.jsonl"])
        #expect(throws: Suggester.Failure.noneYet) { try desk.newest(of: "a", in: "/") }
        // Whoever looks for the next one knows it.
        #expect(try log().sentences == ["alerts"])

        try log().add("previews")
        #expect(try look(minute: 4, tokens: 9) == .suggestion("previews"))
        try log().add("alerts")
        #expect(try look(minute: 5, tokens: 9) == .suggestion("alerts"))
    }

    @Test("While one is being built another one can come, and that stays")
    func settlingAnother() throws {
        _ = try look()
        try log().add("alerts")
        _ = try desk.newest(of: "a", in: "/")
        try log().add("previews")
        #expect(throws: Suggester.Failure.isAnother) { try desk.settle("a", in: "/", now: time(1)) }
        #expect(try look(minute: 1) == .suggestion("previews"))
        // One that was told that there is none has found an idea of its own, and does not mean this one.
        #expect(throws: Suggester.Failure.noneYet) { try desk.newest(of: "c", in: path("other")) }
        try log("other").add("maps")
        #expect(throws: Suggester.Failure.isAnother) { try desk.settle("c", in: path("other"), now: time(1)) }
        // Another session has not asked for any, so it means the one that it shows.
        _ = try look("b", minute: 1)
        try desk.settle("b", in: "/", now: time(2))
        #expect(try look(minute: 2) == .awaited)
        // And once the first one has asked again, it means that.
        try log().add("widgets")
        #expect(try desk.newest(of: "a", in: "/") == "widgets")
        try desk.settle("a", in: "/", now: time(3))
        #expect(try log().current == nil)
    }

    @Test("The one from when a project was new does not come back when that of the codebase is settled")
    func settledWithFormerStandIn() throws {
        _ = try look(tokens: 9)
        try prepared(desk.log(ofSession: "a")).add("an app")
        try log().add("alerts")
        try desk.settle("a", in: "/", now: time(1))
        #expect(try look(minute: 1.1, tokens: 9) == .awaited)
        #expect(throws: Suggester.Failure.noneYet) { try desk.newest(of: "a", in: "/") }
    }

    @Test("After a clock that was set back, one that is settled does not ask again and again")
    func clockSetBackAfterSettling() throws {
        _ = try look(in: "home", tokens: 9)
        try prepared(desk.log(ofSession: "a")).add("alerts")
        try desk.settle("a", in: "/", now: time(600))
        for minute in 1...5 {
            _ = try look(in: "home", minute: Double(minute), tokens: 9 + minute)
            desk.log(ofSession: "a").recordMiss(.tooLittle, at: time(Double(minute) + 0.1))
        }
        // As often as without it: with a break that gets twice as long each time.
        #expect(asked.requests.count == 3)
    }

    @Test("When nothing comes of it after one is settled, the next try takes as long as after any other failure")
    func failureAfterSettling() throws {
        _ = try look(tokens: 9)
        try log().add("alerts")
        try desk.settle("a", in: path("code"), now: time(1))
        _ = try look(minute: 1.1, tokens: 9)
        try log().recordMiss(.failed, at: time(2))
        #expect(try look(minute: 3, tokens: 10) == .failed)
        #expect(asked.requests.count == 2)
        _ = try look(minute: 33, tokens: 11)
        #expect(asked.requests.count == 3)
    }

    @Test("The one for what a session is about makes room as well, also where it stands in for that of a codebase")
    func settlingOfSession() throws {
        for (folder, name) in [("home", "-"), ("code", "code")] {
            asked.requests = []
            _ = try look(name, in: folder, tokens: 9)
            try prepared(desk.log(ofSession: name)).add("alerts")
            #expect(try look(name, in: folder, minute: 1, tokens: 9) == .suggestion("alerts"))
            try desk.settle(name, in: "/", now: time(2))
            #expect(try look(name, in: folder, minute: 2.1, tokens: 9) == .awaited)
            let request = "\(name) \(name) /\(name).jsonl"
            #expect(asked.requests == [request, request])
        }
    }

    @Test(
        "Whoever asks for the next one just after the last one is settled gets that as well",
        .timeLimit(.minutes(1)))
    func waitingForNext() throws {
        _ = try look()
        let log = try log()
        try log.add("alerts")
        try desk.settle("a", in: "/", now: Date())
        let isAwaited = DispatchSemaphore(value: 0)
        Thread {
            isAwaited.wait()
            try? log.add("previews")
        }.start()
        let next = try desk.newest(of: "a", in: "/", patience: .seconds(50)) { isAwaited.signal() }
        #expect(next == "previews")

        // When nobody has begun to write one by now, nobody will.
        try desk.settle("a", in: "/", now: Date(timeIntervalSinceNow: -RequestBook.startup - 1))
        #expect(throws: Suggester.Failure.noneYet) {
            try desk.newest(of: "a", in: "/", patience: .seconds(50)) { Issue.record("There is nothing to wait for.") }
        }
    }

    @Test(
        "Whoever asks for one that was asked for only just now waits until that has come to nothing",
        .timeLimit(.minutes(1)))
    func waitingForRequest() throws {
        let log = try log()
        let input = try #require(
            StatusInput(json: Data(#"{"session_id": "a", "workspace": {"current_dir": "\#(path("code"))"}}"#.utf8)))
        #expect(desk.nextStep(for: input, now: Date()) == .awaited)
        let isAwaited = DispatchSemaphore(value: 0)
        Thread {
            isAwaited.wait()
            log.recordMiss(.failed, at: Date())
        }.start()
        let duration = SuspendingClock().measure {
            #expect(throws: Suggester.Failure.hasFailed) {
                try desk.newest(of: "a", in: "/", patience: .seconds(50)) { isAwaited.signal() }
            }
        }
        #expect(duration < .seconds(RequestBook.startup / 2))
    }

    @Test(
        "Whoever asks for the first one while it is being written gets it as soon as it is there",
        .timeLimit(.minutes(1)))
    func waiting() throws {
        _ = try look()
        let log = try log()
        let (isHeld, isAwaited) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        Thread {
            _ = try? FolderLock.holding(log.folder) {
                isHeld.signal()
                isAwaited.wait()
                try log.add("alerts")
            }
        }.start()
        isHeld.wait()
        #expect(throws: Suggester.Failure.alreadyAsked) {
            try desk.newest(of: "a", in: "/", patience: .milliseconds(2))
        }
        let first = try desk.newest(of: "a", in: "/", patience: .seconds(50)) { isAwaited.signal() }
        #expect(first == "alerts")
        // While the next one is being written, there is one.
        let same = try FolderLock.holding(log.folder, patience: .seconds(10)) {
            try desk.newest(of: "a", in: "/", patience: .seconds(50)) { Issue.record("Nobody has to wait.") }
        }
        #expect(same == "alerts")
    }
}
