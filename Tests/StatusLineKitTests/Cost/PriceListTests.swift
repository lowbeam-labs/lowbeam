import Foundation
import Testing

@testable import StatusLineKit

struct PriceListTests {
    private final class Server {
        var answer: Download.Answer?
        var marks: [String?] = []
        var requests = 0
    }

    private let folder: TemporaryFolder
    private let server = Server()
    private let list: PriceList
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let page = Data("| Claude Opus 5.6 | $4 / MTok | $5 / MTok | $8 / MTok | $0.20 / MTok | $20 / MTok |".utf8)

    init() throws {
        folder = try TemporaryFolder()
        list = PriceList(
            cache: Cache(folder: folder.url), ask: { [server] in server.requests += 1 },
            download: { [server] _, mark in
                server.marks.append(mark)
                return server.answer
            })
    }

    @Test("The table is asked for at once, and again after a day")
    func rhythm() {
        #expect(list.prices(now: start).isEmpty)
        #expect(server.requests == 1)
        server.answer = .page(page, mark: "v1")
        list.update(now: start + 5)
        #expect(list.prices(now: start + 60).map(\.input) == [4])
        #expect(list.prices(now: start + 86_000).count == 1)
        #expect(server.requests == 1)
        #expect(list.prices(now: start + 86_500).count == 1)
        #expect(list.prices(now: start + 86_510).count == 1)
        #expect(server.requests == 2)
    }

    @Test("Without a table there is another try every hour, and a page without prices changes nothing")
    func failures() {
        _ = list.prices(now: start)
        list.update(now: start)
        _ = list.prices(now: start + 3500)
        #expect(server.requests == 1)
        _ = list.prices(now: start + 3700)
        #expect(server.requests == 2)
        server.answer = .page(page, mark: "v1")
        list.update(now: start + 3700)
        for answer in [.page(Data("moved".utf8), mark: "v2"), .unchanged, nil] as [Download.Answer?] {
            server.answer = answer
            list.update(now: start + 3800)
            #expect(list.prices(now: start + 3800).count == 1)
        }
        #expect(server.marks == [nil, nil, "v1", "v1", "v1"])
    }

    @Test("Nobody goes by a table that the page has not confirmed for a month")
    func age() {
        let day = 86_400.0
        _ = list.prices(now: start)
        server.answer = .page(page, mark: "v1")
        list.update(now: start)
        #expect(list.prices(now: start + 29 * day).count == 1)
        #expect(list.prices(now: start + 31 * day).isEmpty)
        server.answer = nil
        list.update(now: start + 31 * day)
        #expect(list.prices(now: start + 31 * day).isEmpty)
        // It is still the same page, so it is as good as new.
        server.answer = .unchanged
        list.update(now: start + 31 * day)
        #expect(list.prices(now: start + 60 * day).count == 1)
        #expect(server.marks == [nil, "v1", "v1"])
    }

    @Test("Where nothing can be remembered, nothing is asked for: it would be again at every refresh")
    func unwritableCache() {
        var list = list
        list.cache = Cache(folder: URL(filePath: "/dev/null/cache"))
        #expect(list.prices(now: start).isEmpty)
        #expect(server.requests == 0)
    }
}
