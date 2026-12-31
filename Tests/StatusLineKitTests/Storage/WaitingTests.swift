import Foundation
import Testing

@testable import StatusLineKit

@Test(
    "Time is over once it has passed, and when the clock was set back, but not when somebody has written a moment later",
    arguments: [
        (0, false), (9.9, false), (10, true), (86_400, true), (-0.3, false), (-60, false), (-60.1, true), (-3600, true),
    ] as [(TimeInterval, Bool)])
func waiting(passed: TimeInterval, isOver: Bool) {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    #expect((start + passed).isOver(10, since: start) == isOver)
}
