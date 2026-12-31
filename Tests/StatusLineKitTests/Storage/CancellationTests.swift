import Darwin
import Foundation
import Testing

@testable import StatusLineKit

struct CancellationTests {
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private static let all = [SIGTERM, SIGINT, SIGHUP]

    private var blocked: [Int32] {
        var signals = sigset_t()
        pthread_sigmask(SIG_BLOCK, nil, &signals)
        return Self.all.filter { sigismember(&signals, $0) == 1 }
    }

    private static func set(_ signals: [Int32]) -> sigset_t {
        var set = sigset_t()
        sigemptyset(&set)
        for signal in signals { sigaddset(&set, signal) }
        return set
    }

    /// Does something while only these signals are blocked, as few of them are in a program. The threads of the tests
    /// have all of them blocked.
    private func whileBlocked(_ signals: [Int32], _ body: () -> Void) {
        var (all, own, former) = (Self.set(Self.all), Self.set(signals), sigset_t())
        pthread_sigmask(SIG_UNBLOCK, &all, &former)
        defer { pthread_sigmask(SIG_SETMASK, &former, nil) }
        pthread_sigmask(SIG_BLOCK, &own, nil)
        body()
    }

    @Test(
        "Until something is done all signals wait, and then the same ones are blocked as before",
        arguments: [[], [SIGTERM]])
    func held(before: [Int32]) {
        whileBlocked(before) {
            Cancellation.held {
                #expect(blocked == Self.all)
                // One can be part of another.
                Cancellation.held {}
                #expect(blocked == Self.all)
                #expect(!Cancellation.isAwaited)
            }
            #expect(blocked == before)
            #expect(throws: (any Error).self) { try Data().writeWhole(to: URL(filePath: "/dev/null/x")) }
            #expect(blocked == before)
        }
    }

    @Test("What is noted as asked for is asked for: nobody can come between the two")
    func noteAndQuestion() {
        let cache = Cache(folder: folder.url)
        var known: [Int?] = []
        whileBlocked([]) {
            let isNoted = cache.store(7, for: "a") {
                #expect(blocked == Self.all)
                known.append(cache.value(for: "a"))
            }
            #expect(isNoted)
        }
        #expect(known == [7])
        // What cannot be noted would be asked for again at every refresh.
        #expect(!Cache(folder: URL(filePath: "/dev/null/x")).store(7, for: "a") { known.append(nil) })
        #expect(known == [7])
    }

    @Test(
        "When somebody ends this program, whatever it waits for is killed at once, also when that says nothing more",
        arguments: ["", "exec >&-; "])
    func waiting(first: String) throws {
        let pipe = folder.url.appending(path: "pipe").path
        mkfifo(pipe, 0o600)
        let script = first + "echo begun > \"$0\"; exec sleep 60"
        let (hasBegun, isOver) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        nonisolated(unsafe) var waiter: pthread_t?
        let start = ContinuousClock.now
        // In a thread of its own, because those of the tests cannot be sent a signal. There it stays blocked to the
        // end: nobody has meant the tests with it.
        Thread {
            var all = Self.set(Self.all)
            pthread_sigmask(SIG_BLOCK, &all, nil)
            waiter = pthread_self()
            hasBegun.signal()
            let program = Command(["/bin/sh", "-c", script, pipe])
            #expect(Command.run([program], in: "/", timeout: .seconds(60)) == [.timedOut])
            #expect(Cancellation.isAwaited)
            isOver.signal()
        }.start()
        hasBegun.wait()
        // This is there once the program has nothing more to do.
        let reader = open(pipe, O_RDONLY)
        var byte: UInt8 = 0
        #expect(read(reader, &byte, 1) == 1)
        close(reader)
        pthread_kill(try #require(waiter), SIGTERM)
        isOver.wait()
        #expect(ContinuousClock.now - start < .seconds(30))
    }

    @Test("Whatever is started meanwhile can be ended like any other program")
    func children() {
        let script = "exec 3> \"$0\"; echo begun >&3; kill -TERM $$; echo alive >&3"
        let pipe = folder.url.appending(path: "pipe").path
        mkfifo(pipe, 0o600)
        let reader = open(pipe, O_RDONLY | O_NONBLOCK)
        defer { close(reader) }
        Cancellation.held {
            let end = Command(["/bin/sh", "-c", script, "/dev/null"]).run(in: "/", timeout: .seconds(50))
            #expect(end == .finished(succeeded: false, output: []))
            Command(["/bin/sh", "-c", script, pipe]).launch(in: "/")
        }
        var event = pollfd(fd: reader, events: Int16(POLLIN), revents: 0)
        #expect(poll(&event, 1, 50_000) == 1)
        _ = fcntl(reader, F_SETFL, 0)
        var (text, byte) = ([UInt8](), UInt8(0))
        while read(reader, &byte, 1) == 1 { text.append(byte) }
        #expect(String(decoding: text, as: UTF8.self) == "begun\n")
    }
}
