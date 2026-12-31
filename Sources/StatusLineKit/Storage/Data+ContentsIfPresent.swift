import Foundation

extension Data {
    /// What is in a file, or nil when there is no such file. Throws when there is one that cannot be read right now,
    /// because whoever took that for no file would write a new one over it.
    init?(contentsIfPresent file: URL) throws {
        do {
            self = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }
}
