import Foundation

extension Date {
    /// Whether that much time has passed since another date. A clock that was set back does not keep anybody waiting. A
    /// date that is less than a minute ahead means something else: another process has written it after this one has
    /// looked at its clock.
    func isOver(_ wait: TimeInterval, since start: Date) -> Bool {
        !(-60..<wait).contains(timeIntervalSince(start))
    }
}
