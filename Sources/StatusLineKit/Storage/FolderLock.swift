import Darwin
import Foundation

/// Lets one process at a time do something with a folder.
enum FolderLock {
    private static let pause: UInt32 = 1000  // microseconds
    /// `O_CLOFORK`, which every macOS knows but no SDK before that of macOS 27 names. No program that is started
    /// meanwhile gets a copy of a lock, not even for the moment until it runs: it would hold the folder for that long
    /// after this one has given it back.
    private static let closesOnFork: Int32 = 0x0800_0000
    private static let flags = O_RDONLY | O_NONBLOCK | O_CLOEXEC | closesOnFork

    /// Creates the folder if need be and runs `body` while holding it, or returns nil when it was not free in any of
    /// the attempts, a millisecond apart. Throws when there can be no such folder. The system frees it when this
    /// process ends, however that happens.
    static func holding<Result>(_ folder: URL, attempts: Int, _ body: () throws -> Result) throws -> Result? {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let lock = try take(folder, attempts: attempts) else { return nil }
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

    /// Waits until the first of these folders that somebody holds is free, for so many attempts at most. `announce` is
    /// called before that.
    static func wait(for folders: [URL], attempts: Int, announce: () -> Void) {
        guard attempts > 0, let folder = folders.first(where: isHeld) else { return }
        announce()
        _ = try? holding(folder, attempts: attempts) {}
    }

    private static func take(_ folder: URL, attempts: Int) throws -> Int32? {
        for attempt in 1...attempts {
            let lock = open(folder.path, O_EXLOCK | flags)
            if lock >= 0 { return lock }
            guard errno == EWOULDBLOCK else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            if attempt < attempts { usleep(pause) }
        }
        return nil
    }
}
