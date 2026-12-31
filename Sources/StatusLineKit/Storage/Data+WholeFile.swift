import Foundation

extension Data {
    /// Puts this into a file whole or, when that is not possible, leaves the file as it is. It cannot be cancelled: the
    /// system writes a new file beside the old one first, and nobody would ever take that away.
    func writeWhole(to file: URL) throws {
        try Cancellation.held { try write(to: file, options: .atomic) }
    }
}
