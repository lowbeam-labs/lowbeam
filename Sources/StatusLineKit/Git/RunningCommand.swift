import Darwin

/// A program that was started, and that somebody waits for.
struct RunningCommand {
    /// Whoever ends this program meanwhile waits for so long at most.
    private static let pause: Duration = .milliseconds(100)

    let process: pid_t
    /// Where its output can be read.
    let output: Int32

    /// What comes of it. This can be asked for once.
    func result(until deadline: ContinuousClock.Instant) -> CommandResult {
        defer { close(output) }
        guard let bytes = read(until: deadline), let status = exitStatus(until: deadline) else {
            kill(-process, SIGKILL)
            // Not waited for: a program stuck on a dead disk would hold up its caller even now.
            waitpid(process, nil, WNOHANG)
            return .timedOut
        }
        return .finished(succeeded: status == 0, output: bytes)
    }

    /// How much time is left, or nil when somebody ends this program or the deadline has come.
    private func timeLeft(until deadline: ContinuousClock.Instant) -> Duration? {
        let left = ContinuousClock.now.duration(to: deadline)
        return left > .zero && !Cancellation.isAwaited ? left : nil
    }

    /// Everything up to the end of the output, or nil when there is no time for that.
    private func read(until deadline: ContinuousClock.Instant) -> [UInt8]? {
        var bytes: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            guard let left = timeLeft(until: deadline) else { return nil }
            var event = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
            let pause = min(left, Self.pause) / .milliseconds(1)
            guard poll(&event, 1, Int32(pause.rounded(.up))) > 0 else { continue }
            let count = Darwin.read(output, &buffer, buffer.count)
            if count > 0 {
                bytes.append(contentsOf: buffer[..<count])
            } else if count == 0 || errno != EINTR {
                return bytes
            }
        }
    }

    /// The output has ended, so the exit is due at once; a program that lingers still has only its time.
    private func exitStatus(until deadline: ContinuousClock.Instant) -> Int32? {
        var status: Int32 = 0
        while waitpid(process, &status, WNOHANG) == 0 {
            guard timeLeft(until: deadline) != nil else { return nil }
            usleep(200)
        }
        return status
    }
}
