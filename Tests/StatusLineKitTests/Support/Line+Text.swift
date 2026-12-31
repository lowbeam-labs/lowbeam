@testable import StatusLineKit

extension Line {
    /// What stands in it, without the colors.
    var text: String { runs.map(\.text).joined() }
}
