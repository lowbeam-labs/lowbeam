import Foundation
import Testing

@testable import StatusLineKit

struct TopicDeskTests {
    /// Remembers which sessions were looked up.
    private final class Asked {
        var sessions: [String] = []
    }

    private let temporary: TemporaryFolder
    private let desk: TopicDesk
    private let asked = Asked()
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        temporary = try TemporaryFolder()
        desk = TopicDesk(
            cache: Cache(folder: temporary.url.appending(path: "cache")),
            ask: { [asked] in asked.sessions.append($0.session ?? "-") })
        try goOn()
    }

    private var file: URL { temporary.url.appending(path: "conversation.jsonl") }

    /// The conversation goes on.
    private func goOn() throws {
        let old = (try? Data(contentsOf: file)) ?? Data()
        try (old + Data("line\n".utf8)).write(to: file)
    }

    private func topic(minute: Double, of session: String = "a", _ desk: TopicDesk? = nil) -> String? {
        (desk ?? self.desk).subject(of: .init(session: session, transcript: file.path), now: start + minute * 60)?.topic
    }

    @Test("A topic is looked up at once, and again after ten minutes if the conversation has gone on")
    func whenItIsLookedUp() throws {
        #expect(topic(minute: 0) == nil)
        #expect(asked.sessions == ["a"])
        desk.set(Subject(topic: "Rain map"), of: "a", now: start + 5)
        #expect(topic(minute: 1) == "Rain map")

        #expect(topic(minute: 11) == "Rain map")
        #expect(asked.sessions.count == 1)
        try goOn()
        #expect(topic(minute: 9) == "Rain map")
        #expect(asked.sessions.count == 1)
        #expect(topic(minute: 12) == "Rain map")
        #expect(topic(minute: 12.2) == "Rain map")
        #expect(asked.sessions.count == 2)
    }

    @Test("A look that comes to nothing keeps the last topic, and is not repeated at every refresh")
    func failure() throws {
        _ = topic(minute: 0)
        #expect([0.2, 5, 9.9].allSatisfy { topic(minute: $0) == nil })
        #expect(asked.sessions.count == 1)
        try goOn()
        _ = topic(minute: 10)
        #expect(asked.sessions.count == 2)
        // The clock was set back.
        try goOn()
        _ = topic(minute: -50)
        #expect(asked.sessions.count == 3)
    }

    @Test("Each session has its own, and without a conversation there is nothing to look up")
    func sessions() {
        _ = topic(minute: 0)
        desk.set(Subject(topic: "Rain map"), of: "a", now: start)
        #expect(topic(minute: 0, of: "b") == nil)
        #expect(desk.subject(of: .init(session: "c"), now: start) == nil)
        #expect(desk.subject(of: .init(session: "c", transcript: "/nowhere"), now: start) == nil)
        #expect(desk.subject(of: .init(transcript: file.path), now: start) == nil)
        #expect(asked.sessions == ["a", "b"])
    }

    @Test("Where nothing can be remembered, nothing is looked up: it would be again at every refresh")
    func unwritableCache() {
        var desk = desk
        desk.cache = Cache(folder: URL(filePath: "/dev/null/cache"))
        #expect(topic(minute: 0, desk) == nil)
        #expect(asked.sessions.isEmpty)
    }

    @Test("Nobody is asked before it is clear who pays for it")
    func unknownPayer() {
        var desk = desk
        desk.isPayerKnown = false
        #expect(topic(minute: 0, desk) == nil)
        #expect(asked.sessions.isEmpty)
        desk.isPayerKnown = true
        #expect(topic(minute: 0, desk) == nil)
        #expect(asked.sessions == ["a"])
    }
}
