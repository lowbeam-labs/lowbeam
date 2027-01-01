import Foundation

enum Waiting {
    private static let pause: UInt32 = 100_000  // microseconds

    /// Waits for as long as something is under way, but no longer than somebody has patience. `announce` is called
    /// before that.
    static func wait(_ patience: Duration, announce: () -> Void, while isUnderway: () -> Bool) {
        guard patience > .zero, isUnderway() else { return }
        announce()
        let end = SuspendingClock.now + patience
        while SuspendingClock.now < end, isUnderway() { usleep(pause) }
    }
}
