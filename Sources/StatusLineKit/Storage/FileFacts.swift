import Darwin

/// What the system says about a file without opening it.
struct FileFacts {
    var size: UInt64
    /// When it was last written to, in seconds since 1970.
    var changedAt: Double

    /// Nil when there is no such file.
    init?(of path: String) {
        var status = stat()
        guard stat(path, &status) == 0 else { return nil }
        size = UInt64(max(0, status.st_size))
        changedAt = Double(status.st_mtimespec.tv_sec) + Double(status.st_mtimespec.tv_nsec) / 1_000_000_000
    }
}
