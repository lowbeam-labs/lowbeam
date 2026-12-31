import Darwin
import Foundation
import Testing

@testable import StatusLineKit

struct CommandTests {
    @Test("A program reads what it is given, and nothing if it is given nothing")
    func input() {
        let long = String(repeating: "rain ", count: 200_000)
        for text in ["rain", "", long] {
            #expect(
                Command(["cat"]).run(in: "/", input: text, timeout: .seconds(20))
                    == .finished(succeeded: true, output: Array(text.utf8)))
        }
        #expect(Command(["cat"]).run(in: "/", timeout: .seconds(20)) == .finished(succeeded: true, output: []))
    }

    @Test("What it is told is in a file without a name, which nobody else can find")
    func namelessInput() {
        #expect(
            Command(["/usr/bin/stat", "-f", "%l"]).run(in: "/", input: "private", timeout: .seconds(20))
                == .finished(succeeded: true, output: Array("0\n".utf8)))
    }

    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
    }

    private func run(_ script: String, in directory: String = "/", timeout: Duration = .seconds(50)) -> CommandResult {
        Command(["/bin/sh", "-ec", script]).run(in: directory, timeout: timeout)
    }

    /// The end from which to read what other programs write into a new pipe.
    private func openPipe() -> (path: String, reader: Int32) {
        let path = temporary.url.appending(path: "pipe").path
        mkfifo(path, 0o600)
        return (path, open(path, O_RDONLY | O_NONBLOCK))
    }

    @Test func returnsWhatIsPrintedInTheDirectory() {
        #expect(
            run("pwd; echo noise >&2", in: "/usr/bin") == .finished(succeeded: true, output: Array("/usr/bin\n".utf8)))
    }

    @Test func aProgramThatFailsIsToldFromOneThatCannotStart() {
        #expect(run("echo partial; exit 3") == .finished(succeeded: false, output: Array("partial\n".utf8)))
        #expect(run("true", in: "/no/such/directory") == .notStarted)
        #expect(Command(["no-such-program"]).run(in: "/", timeout: .seconds(50)) == .notStarted)
    }

    @Test("At the deadline the program is gone, and so is everything it started")
    func timeout() {
        let pipe = openPipe()
        defer { close(pipe.reader) }

        #expect(run("(sleep 5; echo alive) > '\(pipe.path)' & wait", timeout: .seconds(1)) == .timedOut)

        // The pipe ends when the last program that could write to it is gone. A survivor would write to it first.
        _ = fcntl(pipe.reader, F_SETFL, 0)
        var byte: UInt8 = 0
        #expect(read(pipe.reader, &byte, 1) == 0)
    }

    @Test func endlessOutputDoesNotOutrunTheDeadline() {
        #expect(run("yes", timeout: .milliseconds(300)) == .timedOut)
    }

    @Test("Several programs run at the same time, and one that takes all of it costs the others nothing")
    func several() {
        let scripts = ["sleep 20", "echo first", "exit 3", "sleep 20"].map { Command(["/bin/sh", "-c", $0]) }
        let start = ContinuousClock.now
        let results = Command.run(scripts + [Command(["no-such-program"])], in: "/", timeout: .seconds(2))
        #expect(ContinuousClock.now - start < .seconds(15))
        #expect(
            results == [
                .timedOut, .finished(succeeded: true, output: Array("first\n".utf8)),
                .finished(succeeded: false, output: []), .timedOut, .notStarted,
            ])
        #expect(Command.run([], in: "/", timeout: .seconds(1)).isEmpty)
    }

    @Test("None of them waits for the end of another one before it starts")
    func atTheSameTime() {
        let pipe = temporary.url.appending(path: "pipe").path
        mkfifo(pipe, 0o600)
        // Whoever writes into a pipe is held up until somebody reads from it.
        let results = Command.run(
            ["echo met > '\(pipe)'", "cat '\(pipe)'"].map { Command(["/bin/sh", "-c", $0]) }, in: "/",
            timeout: .seconds(20))
        #expect(
            results == [
                .finished(succeeded: true, output: []), .finished(succeeded: true, output: Array("met\n".utf8)),
            ])
    }

    @Test("A launched program is not waited for, and has neither the terminal nor the process group of its parent")
    func launch() throws {
        let pipe = openPipe()
        defer { close(pipe.reader) }

        Command(["/bin/sh", "-c", "echo $$ > '\(pipe.path)'; exec sleep 60"]).launch(in: "/")

        var event = pollfd(fd: pipe.reader, events: Int16(POLLIN), revents: 0)
        #expect(poll(&event, 1, 50_000) == 1)
        var buffer = [UInt8](repeating: 0, count: 200)
        let count = max(0, read(pipe.reader, &buffer, buffer.count))
        let process = try #require(Int32(String(decoding: buffer[..<count], as: UTF8.self).dropLast()))
        defer { kill(process, SIGKILL) }
        // Whoever has begun a session leads its first process group, and has no terminal.
        #expect(getsid(process) == process)
    }

    @Test("What git says about a real repository is read as it is meant, and git writes nothing there")
    func git() throws {
        let setUp = run(
            """
            export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
            mkdir repository; cd repository
            git init --quiet --initial-branch=topic/rain
            echo one > a; echo same > same; git add .
            git -c user.name=t -c user.email=t@example.com commit --quiet --message=one
            git clone --quiet . ../clone
            git -c user.name=t -c user.email=t@example.com commit --quiet --allow-empty --message=two
            cd ../clone; git fetch --quiet
            git -c user.name=t -c user.email=t@example.com commit --quiet --allow-empty --message=three
            printf 'two\nthree\n' > a; echo > new; touch -t 202001010000 same
            git -c user.name=t mv a b
            """, in: temporary.url.path)
        #expect(setUp == .finished(succeeded: true, output: []))
        let repository = temporary.url.appending(path: "clone")
        // It would put away there that it has looked into a file for nothing.
        let index = repository.appending(path: ".git/index")
        let before = try Data(contentsOf: index)
        let reader = GitStatusReader(
            cache: Cache(folder: temporary.url.appending(path: "cache")), changes: Self.changes, ask: { _, _ in })
        // The file that has moved has one line less and two more. Nobody has told git about the new one.
        let session = SessionReference(start: repository.path)
        var status = reader.status(of: repository.path, for: session, now: .now)
        #expect(status?.commit?.count == 40)
        status?.commit = nil
        #expect(
            status
                == GitStatus(
                    head: .branch("topic/rain"), changes: .init(staged: 1, unstaged: 2, added: 1),
                    lines: .init(added: 2, removed: 1), ahead: 1, behind: 1))
        #expect(try Data(contentsOf: index) == before)
    }

    /// On a busy machine git may need more than the time it has in the status line.
    private static func changes(in directory: String, startedIn start: String?, _: Duration) -> [CommandResult] {
        GitCommands.changes(in: directory, startedIn: start, within: .seconds(50))
    }

    @Test("Before the first commit the files are known, but no lines")
    func newRepository() {
        let setUp = run(
            "export GIT_CONFIG_GLOBAL=/dev/null; git init --quiet --initial-branch=main; echo > a; git add a",
            in: temporary.url.path)
        #expect(setUp == .finished(succeeded: true, output: []))
        let reader = GitStatusReader(
            cache: Cache(folder: temporary.url.appending(path: "cache")), changes: Self.changes, ask: { _, _ in })
        // The cache is made before git looks.
        let status = reader.status(of: temporary.url.path, for: SessionReference(), now: .now)
        #expect(status == GitStatus(head: .branch("main"), changes: .init(staged: 1, added: 1)))
    }
}
