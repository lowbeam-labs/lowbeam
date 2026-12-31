import Darwin
import Foundation

/// What macOS knows about a program that is running.
struct RunningProgram {
    /// Such as zsh.
    var name: String
    /// The ID of the process that has started it.
    var parent: Int32
    var start: Date

    /// What only starts other programs and waits for them.
    private static let shells: Set = [
        "sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish", "timeout", "gtimeout", "time",
    ]

    init(name: String, parent: Int32, start: Date) {
        (self.name, self.parent, self.start) = (name, parent, start)
    }

    /// Nil when there is no process with this ID.
    init?(id: Int32) {
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var request = [CTL_KERN, KERN_PROC, KERN_PROC_PID, id]
        guard sysctl(&request, u_int(request.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
        let time = process.kp_proc.p_un.__p_starttime
        let name = withUnsafeBytes(of: process.kp_proc.p_comm) { Array($0.prefix { $0 != 0 }) }
        self.init(
            name: String(decoding: name, as: UTF8.self),
            parent: process.kp_eproc.e_ppid,
            start: Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000))
    }

    /// This program itself.
    static var this: RunningProgram? { RunningProgram(id: getpid()) }

    /// The process of Claude Code that has started this program. That is the parent, but when the user has made more of
    /// the command in the settings than a call of this program, a shell of its own is between the two each time.
    static let claudeCode: Int32 = origin(of: getppid()) { RunningProgram(id: $0) }

    /// The first one that is not a shell: this one, or whoever has started it.
    static func origin(of process: Int32, _ program: (Int32) -> RunningProgram?) -> Int32 {
        var process = process
        // Nobody nests more of them, and an ID can be another program by the next look.
        for _ in 0..<8 {
            guard let shell = program(process), shells.contains(shell.name), shell.parent > 1 else { break }
            process = shell.parent
        }
        return process
    }
}
