@testable import StatusLineKit

extension Plan {
    /// One that somebody has counted since this time, without a break.
    init(
        done: Int, total: Int, unit: String, began: Double, doneBefore: Int = 0, lastDone: Double, changes: Int,
        lastSaid: Double? = nil
    ) {
        let pace = Pace(done: done - doneBefore, seconds: lastDone - began, changes: changes)
        self.init(done: done, total: total, unit: unit, pace: pace, lastDone: lastDone, lastSaid: lastSaid)
    }
}
