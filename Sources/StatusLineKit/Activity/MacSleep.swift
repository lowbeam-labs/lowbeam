import Darwin

/// macOS has a clock that goes on while the Mac is asleep, and one that stands still then.
enum MacSleep {
    /// For how many seconds the Mac has been asleep since it was started.
    static var total: Double {
        let (all, awake) = (clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        return all > awake ? Double(all - awake) / 1_000_000_000 : 0
    }
}
