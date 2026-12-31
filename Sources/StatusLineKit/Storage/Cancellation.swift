import Darwin

/// How somebody ends this program before it is done: with Ctrl-C, by closing the window, or as Claude Code does it when
/// it begins another refresh.
enum Cancellation {
    private static let signals = [SIGTERM, SIGINT, SIGHUP]

    /// Does something that must not be left half done. Whoever ends this program has to wait until it is over.
    static func held<Result>(_ body: () throws -> Result) rethrows -> Result {
        var held = sigset_t()
        var former = sigset_t()
        sigemptyset(&held)
        for signal in signals { sigaddset(&held, signal) }
        pthread_sigmask(SIG_BLOCK, &held, &former)
        defer { pthread_sigmask(SIG_SETMASK, &former, nil) }
        return try body()
    }

    /// Whether somebody is waiting for that.
    static var isAwaited: Bool {
        var waiting = sigset_t()
        sigpending(&waiting)
        return signals.contains { sigismember(&waiting, $0) == 1 }
    }
}
