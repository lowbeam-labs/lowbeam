import Foundation
import Testing

@testable import StatusLineKit

struct CountBookTests {
    private let folder: TemporaryFolder
    private let book: CountBook

    init() throws {
        folder = try TemporaryFolder()
        book = CountBook(cache: Cache(folder: folder.url.appending(path: "sessions")))
    }

    /// The conversation has begun at 0, if nothing else is said, and somebody has looked at the session before.
    private func look(
        at time: Double, lasting duration: Double, begun: Double? = 0, resumed: Double? = nil, isNew: Bool = false,
        session: String = "s"
    ) -> CountPeriod {
        book.period(
            of: session, lasting: duration, begun: begun, resumedAt: resumed, isNew: isNew,
            now: Date(timeIntervalSince1970: time))
    }

    // MARK: The first look

    @Test("A session that has begun with its count is covered by it, also when the first message comes much later")
    func newSession() {
        #expect(look(at: 5, lasting: 5, begun: nil, isNew: true) == .session)
        #expect(look(at: 20, lasting: 25, isNew: true) == .session)
        #expect(look(at: 9000, lasting: 10_000) == .session)
        // What is measured on a busy Mac, and a login at the very beginning.
        #expect(look(at: 9000, lasting: 8941, session: "t") == .session)
    }

    @Test("What nobody has seen begin has begun when it says so, unless its process has only taken the session up")
    func unknownSession() {
        // As long as nobody can say when the conversation has begun, nobody claims that it was before.
        #expect(look(at: 80_000, lasting: 500, begun: nil) == .session)
        #expect(look(at: 90_000, lasting: 500) == .since(89_500))
        #expect(look(at: 90_010, lasting: 510) == .since(89_500))
        #expect(look(at: 90_000, lasting: 500, resumed: 89_990, session: "t") == .session)
        // The process starts a little earlier than its hook: this one has begun with nothing.
        #expect(look(at: 90_000, lasting: 500, resumed: 89_504, session: "u") == .since(89_500))
    }

    @Test("At the very first look the hook can still be on its way, so nobody claims anything yet")
    func lateHook() {
        #expect(look(at: 90_001, lasting: 500, isNew: true) == .session)
        #expect(!FileManager.default.fileExists(atPath: book.cache.folder.path))
        #expect(look(at: 90_010, lasting: 509, resumed: 90_000) == .session)
        #expect(look(at: 90_020, lasting: 519) == .session)
        // When it is there already, it says at once that there was nothing to go on with.
        #expect(look(at: 90_001, lasting: 2, resumed: 90_000, isNew: true, session: "t") == .since(89_999))
    }

    // MARK: How it goes on

    @Test(
        "After /login it begins anew, once more with the next one, and goes on from there when the session is resumed")
    func logins() {
        #expect(look(at: 3590, lasting: 3595) == .session)
        for (time, duration) in [(4003.0, 3.0), (4010, 10), (4990, 990)] {
            #expect(look(at: time, lasting: duration) == .since(4000))
        }
        // It was closed for more than an hour.
        #expect(look(at: 9010, lasting: 1010) == .since(4000))
        #expect(look(at: 12_000, lasting: 4000) == .since(4000))
        for (time, duration) in [(12_013.0, 3.0), (24_000, 11_990), (90_000, 12_000)] {
            #expect(look(at: time, lasting: duration) == .since(12_010))
        }
        // Another session is none of its business, and neither is a login before the first minute was over.
        #expect(look(at: 90_000, lasting: 90_000, session: "t") == .session)
        #expect(look(at: 40, lasting: 5, session: "u") == .session)
    }

    @Test("A session that is resumed goes on, whether or not a hook tells of it, and however long it was closed")
    func resumed() {
        #expect(look(at: 3590, lasting: 3595) == .session)
        for (time, duration) in [(3700.0, 3606.0), (40_001, 3616), (40_011, 3626), (900_000, 3700)] {
            #expect(look(at: time, lasting: duration) == .session)
        }
    }

    @Test("A look that the Mac has slept through, or a count that stands still meanwhile, is no beginning")
    func sleep() {
        for (time, duration) in [
            (3590.0, 3595.0), (30_000, 3605), (30_010, 30_015), (40_010, 35_015), (126_400, 121_405),
        ] { #expect(look(at: time, lasting: duration) == .session) }
    }

    /// Looks at an open window every ten seconds, or every thousand where that is enough to know.
    private func work(from start: Double, to end: Double, countingSince zero: Double) {
        for time in Array(stride(from: start + 1, to: end, by: 1000)) + [end - 5] {
            _ = look(at: time, lasting: time - zero)
        }
    }

    @Test("After it was killed it begins anew, or goes on from what was noted before, and then something is missing")
    func killed() {
        #expect(look(at: 3590, lasting: 3595) == .session)
        for (time, duration) in [(5003.0, 3.0), (9000, 4000)] {
            #expect(look(at: time, lasting: duration) == .since(5000))
        }
        // Left after an hour, resumed, killed ten hours later, and resumed with that hour.
        for (time, duration) in [(3600.0, 3605.0), (40_000, 38_605)] {
            #expect(look(at: time, lasting: duration, session: "t") == .session)
        }
        for (time, duration, resumed) in [(50_010.0, 3615.0, 50_000.0), (50_100, 3705, 50_000), (99_000, 3725, 98_990)]
        {
            #expect(look(at: time, lasting: duration, resumed: resumed, session: "t") == .incomplete)
        }
        // The next login makes it whole again, since then.
        #expect(look(at: 99_100, lasting: 5, session: "t") == .since(99_095))
    }

    @Test(
        "The same when it was closed for a while before that, no longer than it was open before the first message",
        arguments: [5, 300, 1800, 7200.0])
    func killedAfterABreak(before: Double) {
        work(from: 0, to: 36_000, countingSince: -before)
        // Taken up some minutes later, and killed after twenty hours that nobody has noted.
        let pause = before / 3 + 40
        work(from: 36_000 + pause, to: 108_000, countingSince: pause - before)
        #expect(look(at: 108_000, lasting: 108_000 - pause + before) == .session)
        #expect(look(at: 200_000, lasting: 36_010 + before, resumed: 199_995) == .incomplete)
    }

    @Test("What it goes on from can be from before a login, so it does not say since then")
    func killedAfterLogin() {
        work(from: 0, to: 3600, countingSince: -5)
        // Left with 3605 seconds, taken up at 10,000, a login at 12,000, and a crash at 20,000.
        work(from: 10_000, to: 12_000, countingSince: 6395)
        work(from: 12_000, to: 20_000, countingSince: 12_000)
        #expect(look(at: 21_005, lasting: 3610, resumed: 21_000) == .incomplete)
    }

    @Test("The same when nobody has looked at the session before the login, also when the older one is longer")
    func killedAfterUnknownLogin() {
        work(from: 80_000, to: 95_000, countingSince: 60_000)
        #expect(look(at: 96_010, lasting: 44_610, resumed: 96_000) == .incomplete)
        // Whoever has left it just before is another matter.
        work(from: 80_000, to: 95_000, countingSince: 60_000)
        #expect(look(at: 200_000, lasting: 35_050, resumed: 199_990) == .since(60_000))
    }

    @Test("A note from the first minute is no new beginning when a hook says that the session was taken up after that")
    func shortNote() {
        #expect(look(at: 40, lasting: 40) == .session)
        #expect(look(at: 151, lasting: 41, resumed: 110) == .session)
        #expect(look(at: 36_000, lasting: 35_890, resumed: 110) == .session)
        // Killed after ten hours, and taken up at 40,000 with what was noted when it was left the first time.
        #expect(look(at: 40_001, lasting: 41, resumed: 40_000) == .incomplete)
        // Whoever has seen it begin in the same process does not mind how late the first look comes.
        #expect(look(at: 50_300, lasting: 300, resumed: 40_000) == .since(50_000))
    }

    @Test(
        "A session that was closed for about a minute goes on with one count, however long each look takes",
        arguments: [57, 58, 59, 60, 61.0])
    func closedForAMinute(seconds: Double) {
        #expect(look(at: 10, lasting: 10) == .session)
        work(from: 2000, to: 9000, countingSince: 2000)
        for step in 1...40 {
            let time = 9000 + seconds + 10 * Double(step)
            // Between a tenth of a second and two seconds.
            let delay = 0.1 + 1.9 * Double(step * 7 % 10) / 10
            #expect(look(at: time + delay, lasting: 7000 + 10 * Double(step)) == .since(2000))
        }
    }

    @Test("A count that goes back is not taken for another one that was some minutes shorter")
    func closeCounts() {
        // Left with 505 seconds, taken up at 1000, a login at 30,000, and a crash 200 seconds later.
        work(from: 0, to: 500, countingSince: -5)
        work(from: 1000, to: 30_000, countingSince: 495)
        work(from: 30_000, to: 30_200, countingSince: 30_000)
        #expect(look(at: 40_005, lasting: 510, resumed: 40_000) == .incomplete)
    }

    @Test("What has begun with the conversation covers all of it, also when the clock was set right in between")
    func clock() {
        #expect(look(at: 1000, lasting: 1000) == .session)
        for (time, duration) in [(5003.0, 3.0), (9000, 4000)] {
            #expect(look(at: time, lasting: duration) == .since(5000))
        }
        #expect(look(at: 9010, lasting: 9110) == .session)
        #expect(look(at: 9020, lasting: 4020) == .since(5000))
    }

    @Test("Two windows with the same session count for themselves, also when one of them is resumed the next day")
    func twoWindows() {
        #expect(look(at: 300, lasting: 302) == .session)
        for (time, duration) in [(372.5, 8.3), (460, 95.8)] {
            #expect(look(at: time, lasting: duration).start.map { abs($0 - 364.2) < 0.1 } == true)
        }
        #expect(look(at: 9400, lasting: 9402) == .session)
        #expect(look(at: 90_010, lasting: 9424) == .session)
        #expect(look(at: 95_000, lasting: 105).start.map { abs($0 - 364.2) < 0.1 } == true)
        #expect(look(at: 99_000, lasting: 9500) == .session)
    }

    @Test("What is said about a beginning stays, however late the looks come on a busy Mac")
    func lateLooks() {
        _ = look(at: 100, lasting: 100)
        for (time, duration) in [(5030.0, 10.0), (5040, 28), (5080, 35), (9000, 4000)] {
            #expect(look(at: time, lasting: duration) == .since(5020))
        }
    }

    @Test("Not every look writes a file")
    func writing() throws {
        _ = look(at: 100, lasting: 100)
        let file = try #require(
            FileManager.default.contentsOfDirectory(at: book.cache.folder, includingPropertiesForKeys: nil).first)
        let text = { try String(contentsOf: file, encoding: .utf8) }
        let first = try text()
        for (time, duration) in [(110.0, 105.0), (129, 129)] { _ = look(at: time, lasting: duration) }
        #expect(try text() == first)
        _ = look(at: 130, lasting: 130)
        #expect(try text() != first)
    }

    @Test("Of many windows, those that were used last are remembered")
    func manyWindows() {
        for session in ["s", "t"] {
            _ = look(at: 1000, lasting: 1000, session: session)
            for login in stride(from: 1200, through: 3000, by: 200.0) {
                for duration in [5, 105.0] { _ = look(at: login + duration, lasting: duration, session: session) }
            }
        }
        #expect(look(at: 3110, lasting: 110) == .since(3000))
        #expect(look(at: 3110, lasting: 1910) == .since(1200))
        // The first one is forgotten, so nobody knows anymore what a longer one goes on with.
        #expect(look(at: 9000, lasting: 5000, session: "t") == .incomplete)
        // Another one that has begun with the conversation is known by that.
        #expect(look(at: 9000, lasting: 9000, session: "t") == .session)
    }
}
