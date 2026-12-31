import Foundation
import Testing

@testable import StatusLineKit

struct ClockSettingTests {
    @Test("macOS is asked once an hour, and its answer is kept in between")
    func pause() throws {
        let folder = try TemporaryFolder()
        var (answer, asked) = (true, 0)
        let setting = ClockSetting(
            cache: Cache(folder: folder.url),
            ask: {
                asked += 1
                return answer
            })
        let now = Scenario.now
        #expect(setting.hasTwentyFourHours(now: now))
        answer = false
        #expect(setting.hasTwentyFourHours(now: now + 3599))
        #expect(asked == 1)
        #expect(!setting.hasTwentyFourHours(now: now + 3601))
        #expect(!setting.hasTwentyFourHours(now: now + 3700))
        #expect(asked == 2)
        // The clock of the Mac was set back.
        answer = true
        #expect(setting.hasTwentyFourHours(now: now))
    }
}
