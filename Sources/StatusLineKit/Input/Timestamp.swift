import Foundation

extension Date {
    /// A moment in the form 2027-01-15T08:00:00Z, with or without parts of a second. Nil for everything else.
    init?(timestamp: String) {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let date = (try? style.parse(timestamp)) ?? (try? Date(timestamp, strategy: .iso8601)) else { return nil }
        self = date
    }
}
