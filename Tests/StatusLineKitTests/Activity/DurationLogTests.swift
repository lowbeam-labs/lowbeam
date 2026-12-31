import Foundation
import Testing

@testable import StatusLineKit

struct DurationLogTests {
    private let folder: TemporaryFolder
    private let log: DurationLog

    init() throws {
        folder = try TemporaryFolder()
        log = DurationLog(file: folder.url.appending(path: "commands/commands.json"))
    }

    private func entry(_ ended: Double, _ session: String = "a") -> DurationLog.Entry {
        .init(session: session, ended: ended, seconds: ended + 1)
    }

    private func add(_ ends: [Double], _ session: String = "a") {
        log.add(ends.map { Completion(ended: $0, seconds: $0 + 1) }, of: session)
    }

    @Test("They are kept in the order they have ended, and one that is read twice counts once")
    func order() {
        #expect(log.entries.isEmpty)
        add([5, 9])
        add([9, 7], "b")
        add([9])
        add([])
        #expect(log.entries == [entry(5), entry(7, "b"), entry(9), entry(9, "b")])
    }

    @Test(
        "What has gone on after its end counts once, by the last one, and only what can go on is known by its beginning"
    )
    func laterEnd() {
        let done = { (began: Double?, ended: Double) in Completion(began: began, ended: ended, seconds: ended - 10) }
        log.add([done(10, 50), done(60, 90)], of: "a")
        log.add([done(10, 70)], of: "b")
        log.add([done(10, 80)], of: "a")
        #expect(log.entries.map(\.ended) == [70, 80, 90])
        #expect(log.entries.map(\.seconds) == [60, 70, 80])
        log.add([done(nil, 100)], of: "a")
        log.add([done(nil, 110)], of: "a")
        #expect(log.entries.map(\.ended) == [70, 80, 90, 100, 110])
    }

    @Test("Those of a session come first, then those of all")
    func seconds() {
        add([5, 9])
        add([7], "b")
        #expect(log.seconds(in: "a") == [[6, 10], [6, 8, 10]])
        #expect(log.seconds(in: "c") == [[], [6, 8, 10]])
    }

    @Test("Only the last ones are kept")
    func limit() {
        add((1...300).map(Double.init))
        #expect(log.entries.count == 200)
        #expect(log.entries.first == entry(101))
    }

    @Test("Sessions that add to it at the same moment lose nothing")
    func concurrency() async {
        let log = log
        await withTaskGroup { group in
            for number in 0..<30 { group.addTask { log.add([Completion(ended: 1, seconds: 1)], of: "\(number)") } }
        }
        #expect(log.entries.count == 30)
    }
}
