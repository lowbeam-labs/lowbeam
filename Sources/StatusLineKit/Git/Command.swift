import Darwin
import Darwin.crt_externs
import Foundation

enum CommandResult: Equatable {
    /// It ended by itself, having printed these bytes.
    case finished(succeeded: Bool, output: [UInt8])
    case timedOut
    case notStarted

    /// Whether it has done what it was asked for.
    var isSuccess: Bool { if case .finished(succeeded: true, _) = self { true } else { false } }
}

/// A program and its arguments, run without a shell.
struct Command {
    var arguments: [String]

    init(_ arguments: [String]) {
        self.arguments = arguments
    }

    /// Runs it in a directory, with a text as its standard input if there is one. When the time is up, or somebody ends
    /// this program, it is killed along with everything it started, so nothing of it is left.
    func run(in directory: String, input: String? = nil, timeout: Duration) -> CommandResult {
        Cancellation.held {
            let deadline = ContinuousClock.now + timeout
            return start(in: directory, input: input)?.result(until: deadline) ?? .notStarted
        }
    }

    /// Runs several of them at the same time, all within the time for one.
    static func run(_ commands: [Command], in directory: String, timeout: Duration) -> [CommandResult] {
        Cancellation.held {
            let deadline = ContinuousClock.now + timeout
            // When one has taken all of the time, those after it can still hand over what they have.
            return commands.map { $0.start(in: directory, input: nil) }.map {
                $0?.result(until: max(deadline, .now + handover)) ?? .notStarted
            }
        }
    }

    private static let handover: Duration = .milliseconds(10)

    /// Whoever starts it has to ask for its result, or something of it is left.
    private func start(in directory: String, input: String?) -> RunningCommand? {
        var file: FileHandle?
        if let input {
            file = Self.namelessFile(with: input)
            guard file != nil else { return nil }
        }
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return nil }
        // A process group of its own, so that the kill reaches its children. Ctrl-C does not reach any of them then.
        let process = spawn(
            in: directory, input: file?.fileDescriptor, output: ends[1], flags: POSIX_SPAWN_SETPGROUP)
        close(ends[1])
        guard let process else {
            close(ends[0])
            return nil
        }
        return RunningCommand(process: process, output: ends[0])
    }

    /// Starts it in a directory and leaves it to itself. In a session of its own, it goes on when this program has
    /// ended or its terminal is closed; what it prints is lost.
    func launch(in directory: String) {
        _ = spawn(in: directory, input: nil, output: nil, flags: POSIX_SPAWN_SETSID)
    }

    /// A file with a text, for as long as somebody has it open. It has no name, so nobody else can find it, and nothing
    /// of it is left however this ends. Nil when there is no place for it.
    private static func namelessFile(with text: String) -> FileHandle? {
        var path = Array((NSTemporaryDirectory() + "/lowbeam.XXXXXX").utf8CString)
        let descriptor = mkostemp(&path, O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        unlink(path)
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try file.write(contentsOf: Data(text.utf8))
            try file.seek(toOffset: 0)
            return file
        } catch {
            return nil
        }
    }

    private func spawn(in directory: String, input: Int32?, output: Int32?, flags: Int32) -> pid_t? {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addchdir_np(&actions, directory)
        if let input {
            posix_spawn_file_actions_adddup2(&actions, input, STDIN_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        }
        if let output {
            posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        }
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)

        // It inherits no descriptors but the three above, and can be ended by any signal.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var signals = sigset_t()
        sigemptyset(&signals)
        posix_spawnattr_setsigmask(&attributes, &signals)
        posix_spawnattr_setflags(
            &attributes, Int16(flags | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK))
        posix_spawnattr_setpgroup(&attributes, 0)

        let strings = arguments.map { strdup($0) }
        defer { for string in strings { free(string) } }
        var process: pid_t = 0
        let error = posix_spawnp(
            &process, arguments[0], &actions, &attributes, strings + [nil], _NSGetEnviron().pointee)
        return error == 0 ? process : nil
    }
}
