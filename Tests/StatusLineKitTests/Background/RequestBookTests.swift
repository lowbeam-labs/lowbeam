import Foundation
import Testing

@testable import StatusLineKit

struct RequestBookTests {
    private let temporary: TemporaryFolder
    private let book: RequestBook
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        temporary = try TemporaryFolder()
        book = RequestBook(cache: Cache(folder: temporary.url), name: "asked", process: 7)
    }

    /// Asks at a second, and says what came of it and whether a run began.
    private func ask(
        _ root: String? = "/a", session: String = "s", at second: Double, tokens: Int? = 9, lastWord: Double? = nil,
        due: Bool = true, book: RequestBook? = nil
    ) -> (outcome: RequestBook.Outcome, hasRun: Bool) {
        var hasRun = false
        let outcome = (book ?? self.book).ask(
            for: root, in: session, tokens: tokens, lastWord: lastWord.map { start + $0 }, now: start + second,
            ifDue: { _ in due }, run: { hasRun = true })
        return (outcome, hasRun)
    }

    private func request(at second: Double, count: Int) -> RequestBook.Request {
        .init(root: "/a", at: start + second, tokens: 9, count: count)
    }

    @Test("A run is under way until it has had time to begin, or has left word")
    func startup() {
        #expect(ask(at: 0) == (.underway(request(at: 0, count: 1)), true))
        #expect(ask(at: 29) == (.underway(request(at: 0, count: 1)), false))
        #expect(ask(at: 29, lastWord: -5) == (.underway(request(at: 0, count: 1)), false))
        #expect(ask(at: 29, lastWord: 3, due: false) == (.idle(request(at: 0, count: 1)), false))
        #expect(ask(at: 30) == (.underway(request(at: 30, count: 2)), true))
    }

    @Test("It counts from the first message on")
    func count() {
        #expect(ask(at: 0, tokens: nil).outcome == .underway(.init(root: "/a", at: start, tokens: nil, count: 0)))
        #expect(ask(at: 40).outcome == .underway(request(at: 40, count: 1)))
    }

    @Test("What is not due is not asked for, and the last request is known")
    func idle() {
        #expect(ask(at: 0, due: false) == (.idle(nil), false))
        _ = ask(at: 1)
        #expect(ask(at: 50, due: false) == (.idle(request(at: 1, count: 1)), false))
    }

    @Test("The next project waits for ten minutes, in this session alone")
    func pause() {
        _ = ask(at: 0)
        #expect(ask("/b", at: 599) == (.postponed, false))
        #expect(ask(nil, at: 599) == (.postponed, false))
        #expect(ask("/b", session: "t", at: 599).hasRun)
        #expect(ask("/b", at: 600).hasRun)
        #expect(ask("/a", at: 700) == (.postponed, false))
    }

    @Test("Back in a project, a session still knows what it asked for there")
    func comingBack() {
        _ = ask(at: 0)
        _ = ask("/b", at: 600)
        #expect(ask(at: 1300, due: false) == (.idle(request(at: 0, count: 1)), false))
        #expect(ask(at: 1300) == (.underway(request(at: 1300, count: 2)), true))
    }

    @Test("When a session has last asked is known for each project, in every window")
    func lastRequest() {
        _ = ask(at: 0)
        _ = ask("/b", at: 600)
        let other = RequestBook(cache: book.cache, name: "asked", process: 8)
        for book in [book, other] {
            #expect(["/a", "/b", "/c"].map { book.lastRequest(for: $0, in: "s") } == [start, start + 600, nil])
        }
        #expect(book.lastRequest(for: "/a", in: "t") == nil)
    }

    @Test("Each kind of request has pages of its own")
    func names() {
        _ = ask(at: 0)
        let other = RequestBook(cache: book.cache, name: "scouted", process: 7)
        #expect(ask("/b", at: 1, book: other).hasRun)
    }

    @Test("Of two windows with the same session each knows what it has asked for itself")
    func twoWindows() {
        let second = RequestBook(cache: book.cache, name: "asked", process: 8)
        _ = ask(at: 0)
        // One that has not asked for anything yet goes on from the other one, as when the session is opened again.
        #expect(ask(at: 40, tokens: 5, due: false, book: second).outcome == .idle(request(at: 0, count: 1)))
        #expect(ask("/b", at: 40, book: second).outcome == .postponed)
        #expect(ask(at: 50, tokens: 5, book: second).hasRun)
        #expect(ask(at: 90, due: false).outcome == .idle(request(at: 0, count: 1)))
        let newer = RequestBook.Request(root: "/a", at: start + 50, tokens: 5, count: 2)
        #expect(ask(at: 90, tokens: 5, due: false, book: second).outcome == .idle(newer))
        let third = RequestBook(cache: book.cache, name: "asked", process: 9)
        #expect(ask(at: 90, due: false, book: third).outcome == .idle(newer))
    }

    @Test("Where nothing can be written down, nothing is asked for")
    func unwritable() {
        let book = RequestBook(cache: Cache(folder: URL(filePath: "/dev/null/cache")), name: "asked", process: 7)
        #expect(ask(at: 0, book: book) == (.idle(nil), false))
    }
}
