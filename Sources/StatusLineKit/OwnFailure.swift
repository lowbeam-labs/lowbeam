import Foundation

/// An error of this program. What it says about itself is meant for the user.
package protocol OwnFailure: Error, CustomStringConvertible {}

extension Error {
    /// What to tell the user about an error of this program, or of macOS.
    package var words: String { self is any OwnFailure ? "\(self)" : localizedDescription }
}
