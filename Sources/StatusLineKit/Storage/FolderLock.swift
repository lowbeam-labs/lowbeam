import Darwin
import Foundation

/// Lets one process at a time do something with a folder.
enum FolderLock {
    /// Between two attempts, in microseconds. macOS can make more of it, so nobody can count on their number.
    private static let pause: UInt32 = 1000
    /// `O_CLOFORK`, which every macOS knows but no SDK before that of macOS 27 names. No program that is started
    /// meanwhile gets a copy of a lock, not even for the moment until it runs: it would hold the folder for that long
    /// after this one has given it back.
    private static let closesOnFork: Int32 = 0x0800_0000
    private static let flags = O_RDONLY | O_NONBLOCK | O_CLOEXEC | closesOnFork

    /// Creates the folder if need be and runs `body` while holding it, or returns nil when it was not free for as long
    /// as somebody has patience. Throws when there can be no such folder. The system frees it when this process ends,
    /// however that happens.
    static func holding<Result>(
        _ folder: URL, patience: Duration = .zero, _ body: () throws -> Result
    ) throws -> Result? {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let lock = try take(folder, patience: patience) else { return nil }
        defer { close(lock) }
        return try body()
    }

    /// Whether somebody holds a folder at this moment. A folder that does not exist is not created. Any number of
    /// processes can look at the same time without taking one another for its holder.
    static func isHeld(_ folder: URL) -> Bool {
        let lock = open(folder.path, O_SHLOCK | flags)
        guard lock < 0 else {
            close(lock)
            return false
        }
        return errno == EWOULDBLOCK
    }

    private static func take(_ folder: URL, patience: Duration) throws -> Int32? {
        let end = SuspendingClock.now + patience
        while true {
            let lock = open(folder.path, O_EXLOCK | flags)
            if lock >= 0 { return lock }
            guard errno == EWOULDBLOCK else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            guard SuspendingClock.now < end else { return nil }
            usleep(pause)
        }
    }
}
