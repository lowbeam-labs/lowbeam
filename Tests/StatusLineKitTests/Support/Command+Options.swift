@testable import StatusLineKit

extension Command {
    /// What stands behind an option.
    func value(of option: String) -> String? { arguments.firstIndex(of: option).map { arguments[$0 + 1] } }
}
