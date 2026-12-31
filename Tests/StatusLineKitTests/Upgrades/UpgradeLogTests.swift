import Foundation
import Testing

@testable import StatusLineKit

extension UpgradeLog.Find {
    /// A find that is about the thing with this number.
    static func number(_ number: Int) -> UpgradeLog.Find {
        .init(
            text: "thing\(number) helps", name: "thing\(number)", why: "because",
            item: RadarItem(kind: .news, source: "Notes", text: "thing\(number) is here"),
            at: Date(timeIntervalSince1970: 1_700_000_000))
    }
}

struct UpgradeLogTests {
    private let temporary: TemporaryFolder
    private let log: UpgradeLog
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        temporary = try TemporaryFolder()
        log = UpgradeLog(folder: temporary.url)
    }

    private func isDue(hour: Double) -> Bool { log.isDue(now: start + hour * 3600) }

    @Test("A find stands for six hours before anybody looks for a better one")
    func rhythm() throws {
        #expect(isDue(hour: 0))
        try log.begin(at: start)
        try log.end(at: start, with: .number(1), seen: ["a"])
        #expect(log.current(at: start) == .number(1))
        #expect(log.seen == ["a"])
        #expect(!isDue(hour: 5.9))
        #expect(isDue(hour: 6))

        try log.end(at: start + 6 * 3600, seen: ["a", "b"])
        #expect(log.current(at: start) == .number(1))
        #expect(log.seen == ["a", "b"])
        #expect(!isDue(hour: 11.9))
    }

    @Test("A look that fails, or is cut off, waits for half an hour, then for twice as long each time")
    func failures() throws {
        try log.begin(at: start)
        #expect(!isDue(hour: 0.4))
        #expect(isDue(hour: 0.5))
        try log.begin(at: start)
        #expect(!isDue(hour: 0.9))
        #expect(isDue(hour: 1))
        _ = try (0..<40).map { _ in try log.begin(at: start) }
        #expect(!isDue(hour: 255))
        #expect(isDue(hour: 256))

        try log.end(at: start, with: .number(1), seen: [])
        #expect(log.look == .init(at: start, failures: 0))
    }

    @Test("A find that is settled makes room at once, and is not forgotten; one that is not shown can be settled, too")
    func settling() throws {
        try log.end(at: start, with: .number(1), seen: [])
        try log.settle(UpgradeLog.Find.number(1).item.id)
        #expect(log.current(at: start) == nil)
        #expect(isDue(hour: 0))
        try log.end(at: start, with: .number(2), seen: [])
        try log.end(at: start, with: .number(3), seen: [])
        try log.settle(UpgradeLog.Find.number(2).item.id)
        #expect(log.current(at: start) == .number(3))
        #expect(log.finds.map(\.isSettled) == [true, true, false])
    }

    @Test("After two weeks a find is not shown anymore, and the next one is due")
    func lifetime() throws {
        try log.end(at: start, with: .number(1), seen: [])
        let end = start + 14 * 24 * 3600
        try log.end(at: end - 60, seen: [])
        #expect(log.current(at: end - 1) == .number(1))
        #expect(!log.isDue(now: end - 1))
        #expect(log.current(at: end) == nil)
        #expect(log.isDue(now: end))
    }

    @Test("A look that has cost something for nothing waits for as long as a find stands")
    func paidFailure() throws {
        try log.begin(at: start)
        try log.markPaid()
        #expect(!isDue(hour: 5.9))
        #expect(isDue(hour: 6))
        _ = try (1...4).map { _ in try log.begin(at: start) }
        try log.markPaid()
        #expect(!isDue(hour: 7.9))
        #expect(isDue(hour: 8))
        try log.begin(at: start)
        #expect(log.look?.wasPaid == nil)
    }

    @Test func theLastFiftyAreKept() throws {
        _ = try (1...53).map { try log.end(at: start, with: .number($0), seen: []) }
        #expect(log.finds.count == 50)
        #expect(log.finds.first == .number(4))
        #expect(log.current(at: start) == .number(53))
    }

    @Test("Whatever has been written into the file, only text comes out of it")
    func tamperedFile() throws {
        var find = UpgradeLog.Find.number(1)
        find.text = "red \u{1B}[31m\u{202E}text\r\n"
        find.why = "\u{7}"
        find.item.text = "\u{1B}]0;title\u{7}proof"
        try log.end(at: start, with: find, seen: [])
        #expect(log.current(at: start)?.text == "red [31mtext")
        #expect(log.current(at: start)?.why == "")
        #expect(log.current(at: start)?.item.text == "]0;titleproof")

        find.text = "\u{1B}\u{7}"
        try log.end(at: start, with: find, seen: [])
        #expect(log.finds.count == 1)
    }

    @Test("A damaged file begins anew, and a clock that was set back does not keep anybody waiting")
    func surprises() throws {
        try log.end(at: start, with: .number(1), seen: [])
        #expect(isDue(hour: -1))
        try Data("{".utf8).write(to: temporary.url.appending(path: "upgrades.json"))
        try Data("{".utf8).write(to: temporary.url.appending(path: "seen.json"))
        #expect(log.current(at: start) == nil)
        #expect(log.seen.isEmpty)
        #expect(isDue(hour: 0))
    }
}
