import Foundation
import Testing

@testable import StatusLineKit

struct WaitingTests {
    @Test("Nobody waits for what is not under way, or without patience, and nobody is told that they do")
    func nothing() {
        Waiting.wait(.seconds(60), announce: { Issue.record("There is nothing to wait for.") }, while: { false })
        Waiting.wait(.zero, announce: { Issue.record("Nobody wants to wait.") }, while: { true })
    }

    @Test("Whoever waits is told so once, and goes on as soon as it is over, or when they have no patience any longer")
    func something() {
        var (announcements, looks) = (0, 0)
        let isUnderway = {
            looks += 1
            return looks < 4
        }
        Waiting.wait(.seconds(60), announce: { announcements += 1 }, while: isUnderway)
        #expect((announcements, looks) == (1, 4))

        let duration = SuspendingClock().measure {
            Waiting.wait(.milliseconds(400), announce: { announcements += 1 }, while: { true })
        }
        #expect(duration >= .milliseconds(400) && duration < .seconds(20))
        #expect(announcements == 2)
    }
}
