import Darwin
import Foundation
import Testing

@testable import StatusLineKit

struct RunningProgramTests {
    @Test("macOS tells what a program is called, who has started it and when, and nothing about one that is not there")
    func facts() throws {
        let program = try #require(RunningProgram.this)
        // Another part of macOS says the same, to the microsecond: several can start within a second.
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        try #require(proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, size) == size)
        #expect(info.pbi_start_tvusec > 0)
        let start = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        #expect(program.start == Date(timeIntervalSince1970: start))
        #expect(program.parent == getppid())
        #expect(ProcessInfo.processInfo.processName.hasPrefix(program.name))
        #expect(!program.name.isEmpty)
        // Nobody has started the first one.
        let first = try #require(RunningProgram(id: 1))
        #expect((first.name, first.parent) == ("launchd", 0))
        #expect(RunningProgram(id: -1) == nil)
    }

    @Test(
        "A shell between Claude Code and this program does not count, however many there are",
        arguments: [
            // Claude Code itself, a shell in between, and two of them.
            (9, 9), (8, 9), (7, 9),
            // One that has ended by now, the shell of a terminal where nobody else has started it, and a time limit.
            (6, 5), (4, 3), (2, 2), (10, 9),
        ])
    func origin(process: Int32, expected: Int32) {
        let programs: [Int32: (name: String, parent: Int32)] = [
            10: ("timeout", 8),
            9: ("claude", 4), 8: ("sh", 9), 7: ("zsh", 8), 6: ("bash", 5), 4: ("zsh", 3), 3: ("login", 2), 2: ("sh", 1),
        ]
        let origin = RunningProgram.origin(of: process) { id in
            programs[id].map { RunningProgram(name: $0.name, parent: $0.parent, start: Date()) }
        }
        #expect(origin == expected)
    }

    @Test("Shells that seem to have started each other are no trap")
    func circle() {
        #expect(RunningProgram.origin(of: 4) { RunningProgram(name: "sh", parent: $0 + 1, start: Date()) } == 12)
    }
}
