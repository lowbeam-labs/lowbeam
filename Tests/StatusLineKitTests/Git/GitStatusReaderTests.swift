import Foundation
import Testing

@testable import StatusLineKit

struct GitStatusReaderTests {
    /// Answers as it is told to and remembers where it was asked, how long it had, and who wants it asked again.
    private final class FakeGit {
        var result = CommandResult.onBranch("main")
        var lines = CommandResult.printed("3\t1\ta\n")
        /// What goes on while it is at work.
        var meanwhile: () -> Void = {}
        private(set) var directories: [String] = []
        private(set) var timeouts: [Duration] = []
        private(set) var asked: [SessionReference] = []

        func changes(in directory: String, startedIn start: String?, within timeout: Duration) -> [CommandResult] {
            #expect(start == "/start")
            directories.append(directory)
            timeouts.append(timeout)
            meanwhile()
            return [result, lines]
        }

        func ask(_ directory: String, _ session: SessionReference) {
            #expect(directories.last == directory)
            asked.append(session)
        }
    }

    private let git = FakeGit()
    private let temporary: TemporaryFolder
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let s = SessionReference(session: "s", start: "/start")

    init() throws {
        temporary = try TemporaryFolder()
    }

    private func reader(head: GitStatus.Head? = nil) -> GitStatusReader {
        GitStatusReader(
            cache: Cache(folder: temporary.url), changes: git.changes, head: { _ in head }, ask: git.ask)
    }

    private func branch(at seconds: TimeInterval, directory: String = "/a", session: String = "s") -> GitStatus.Head? {
        reader().status(of: directory, for: SessionReference(session: session, start: "/start"), now: start + seconds)?
            .head
    }

    /// Asks git in the background, from one second to another.
    private func update(from begin: TimeInterval, to end: TimeInterval, _ result: CommandResult, _ lines: CommandResult)
    {
        let known = (git.result, git.lines)
        (git.result, git.lines) = (result, lines)
        var times = [begin, end].map { start + $0 }
        reader(head: .branch("main")).update("/a", for: s, now: { times.removeFirst() })
        (git.result, git.lines) = known
    }

    @Test("git is asked once in five seconds")
    func freshness() {
        #expect(branch(at: 0) == .branch("main"))
        git.result = .onBranch("next")

        #expect(branch(at: 4.9) == .branch("main"))
        #expect(branch(at: 5) == .branch("next"))
        #expect(git.directories.count == 2)
    }

    @Test("Each session and each directory has a status of its own")
    func keys() {
        _ = branch(at: 0)
        _ = branch(at: 1, directory: "/b")
        _ = branch(at: 1, session: "t")
        _ = branch(at: 2)
        #expect(git.directories == ["/a", "/b", "/a"])
    }

    @Test("After a timeout the last status stands, and no refresh waits in vain once more")
    func timeout() {
        _ = branch(at: 0)
        git.result = .timedOut
        for second in [60, 64, 65, 70, 95, 100.0] { #expect(branch(at: second) == .branch("main")) }
        #expect(git.directories.count == 2)
        #expect(git.asked.count == 2)
    }

    @Test("After each time in the background git has one try in a refresh, and when it is fast again it stays there")
    func fastAgain() {
        (git.result, git.lines) = (.timedOut, .timedOut)
        _ = branch(at: 0)
        for (begin, tries) in [(1.0, 3), (81, 5)] {
            update(from: begin, to: begin + 4, Self.changed, .printed(""))
            // Its rest lasts for forty seconds.
            for second in [6, 12, 20, 40.0] { _ = branch(at: begin + second) }
            #expect(git.directories.count == tries)
            _ = branch(at: begin + 50)
        }
        #expect(git.asked.count == 3)
        update(from: 132, to: 136, Self.changed, .printed(""))
        (git.result, git.lines) = (.onBranch("next"), .printed(""))
        for second in [140, 145, 150.0] { #expect(branch(at: second) == .branch("next")) }
        #expect(git.directories.count == 9)
        #expect(git.asked.count == 3)
    }

    @Test("What git has said longer than five minutes ago is not shown anymore, the lines as little as the rest")
    func oldAnswers() {
        let reader = reader(head: .branch("main"))
        let status = { (second: Double) in reader.status(of: "/a", for: s, now: start + second) }
        git.result = .printed("# branch.head main\n# branch.ab +2 -1\n1 M. a\n")
        let lines = LineCount(added: 3, removed: 1)
        let whole = GitStatus(head: .branch("main"), changes: .init(staged: 1), lines: lines, ahead: 2, behind: 1)
        #expect(status(0) == whole)
        // The lines come once more.
        git.result = .timedOut
        for second in [100, 299.0] { #expect(status(second) == whole) }
        for (second, lines) in [(305, lines), (399, lines), (405, nil)] as [(Double, LineCount?)] {
            #expect(status(second) == GitStatus(head: .branch("main"), lines: lines))
        }
        // The other way around.
        update(from: 500, to: 501, .printed("# branch.head main\n1 M. a\n"), .printed("3\t1\ta\n"))
        (git.result, git.lines) = (.printed("# branch.head main\n1 M. a\n"), .timedOut)
        for (second, lines) in [(700, lines), (800, lines), (805, nil), (999, nil)] as [(Double, LineCount?)] {
            #expect(status(second) == GitStatus(head: .branch("main"), changes: .init(staged: 1), lines: lines))
        }
        #expect(status(1005) == GitStatus(head: .branch("main")))
    }

    /// The background has not come to an end in time, so git has another try in a refresh.
    private func retry(at second: Double) { update(from: second, to: second, .timedOut, .timedOut) }

    @Test(
        "In a repository that takes git too long, or that it cannot work with, the branch is known all the same",
        arguments: [.timedOut, .notStarted, .finished(succeeded: false, output: [])] as [CommandResult])
    func withoutGit(result: CommandResult) {
        let reader = reader(head: .branch("now"))
        git.result = .printed("# branch.head before\n# branch.ab +2 -1\n? new\n")
        let changes = GitStatus.Changes(unstaged: 1, added: 1)
        #expect(
            reader.status(of: "/a", for: s, now: start)
                == GitStatus(
                    head: .branch("before"), changes: changes, lines: .init(added: 3, removed: 1), ahead: 2, behind: 1))
        (git.result, git.lines) = (result, result)
        #expect(
            reader.status(of: "/a", for: s, now: start + 9) == GitStatus(head: .branch("now"), changes: changes))
        #expect(reader.status(of: "/b", for: s, now: start) == GitStatus(head: .branch("now")))
    }

    @Test(
        "Lines that take git too long are the last known ones of the branch, and before the first commit there are none"
    )
    func slowLines() {
        let reader = reader()
        let lines = { (second: Double) in reader.status(of: "/a", for: s, now: start + second)?.lines }
        #expect(lines(0) == LineCount(added: 3, removed: 1))
        git.lines = .timedOut
        #expect(lines(5) == LineCount(added: 3, removed: 1))
        retry(at: 6)
        git.lines = .printed("")
        #expect(lines(10) == LineCount())
        git.lines = .printed("9\t9\ta\n")
        #expect(lines(15) == LineCount(added: 9, removed: 9))
        (git.result, git.lines) = (.onBranch("next"), .timedOut)
        #expect(lines(20) == nil)
        retry(at: 21)
        for (second, result) in [
            (30, .finished(succeeded: false, output: Array("9\t9\ta\n".utf8))), (50, .notStarted),
        ] as [(Double, CommandResult)] {
            (git.result, git.lines) = (.onBranch("next"), .printed("9\t9\ta\n"))
            #expect(lines(second) == LineCount(added: 9, removed: 9))
            git.lines = result
            #expect(lines(second + 10) == nil)
        }
    }

    @Test("When only the lines come in time, they are new and everything else is what was known")
    func slowStatus() {
        let reader = reader(head: .branch("main"))
        git.result = .printed("# branch.head main\n# branch.ab +2 -1\n1 M. a\n")
        _ = reader.status(of: "/a", for: s, now: start)
        (git.result, git.lines) = (.timedOut, .printed("8\t0\ta\n"))
        #expect(
            reader.status(of: "/a", for: s, now: start + 9)
                == GitStatus(
                    head: .branch("main"), changes: .init(staged: 1), lines: .init(added: 8), ahead: 2, behind: 1))
    }

    @Test func aTimeoutWithNothingCachedShowsNoBranch() {
        git.result = .timedOut
        #expect(branch(at: 0) == nil)
    }

    @Test(
        "A directory that is no repository, or no longer one, has no status, and that is cached as well",
        arguments: [.finished(succeeded: false, output: []), .notStarted] as [CommandResult])
    func failure(result: CommandResult) {
        _ = branch(at: 0)
        git.result = result

        #expect(branch(at: 5) == nil)
        #expect(branch(at: 6) == nil)
        #expect(git.directories.count == 2)
    }

    @Test func aClockSetBackDoesNotKeepAnOldStatus() {
        _ = branch(at: 0)
        _ = branch(at: -3600)
        #expect(git.directories.count == 2)
    }

    @Test("A cache that cannot be written costs a call to git and nothing else")
    func unwritableCache() {
        var reader = reader()
        reader.cache = Cache(folder: URL(filePath: "/dev/null/cache"))
        #expect(reader.status(of: "/a", for: s, now: start)?.head == .branch("main"))
        #expect(reader.status(of: "/a", for: s, now: start)?.head == .branch("main"))
        #expect(git.directories.count == 2)
        git.result = .timedOut
        _ = reader.status(of: "/a", for: s, now: start)
        #expect(git.asked.isEmpty)
    }

    // MARK: In the background

    private static let changed = CommandResult.printed(
        "# branch.oid c1\n# branch.head main\n# branch.ab +0 -1\n1 M. a\n")
    private static let whole = GitStatus(
        head: .branch("main"), commit: "c1", changes: .init(staged: 1), lines: .init(added: 3, removed: 1), ahead: 0,
        behind: 1)

    @Test(
        "Git is asked once more in the background when it was too slow with either of the two, and only then",
        arguments: [
            (.timedOut, .printed(""), true), (.onBranch("main"), .timedOut, true), (.timedOut, .timedOut, true),
            (.onBranch("main"), .printed(""), false), (.notStarted, .notStarted, false),
            (.finished(succeeded: false, output: []), .finished(succeeded: false, output: []), false),
        ] as [(CommandResult, CommandResult, Bool)])
    func isAsked(result: CommandResult, lines: CommandResult, isAsked: Bool) {
        (git.result, git.lines) = (result, lines)
        _ = branch(at: 0, directory: "/b", session: "t")
        #expect(git.asked == (isAsked ? [SessionReference(session: "t", start: "/start")] : []))
    }

    @Test("A refresh waits a moment for git, and the background much longer")
    func timeLimits() {
        git.result = .timedOut
        _ = branch(at: 0)
        update(from: 1, to: 2, Self.changed, git.lines)
        #expect(git.timeouts == [.milliseconds(300), .seconds(25)])
    }

    @Test("Nobody asks again while git can still be at work there")
    func patience() {
        git.result = .timedOut
        for second in [0, 5, 29.9] { _ = branch(at: second) }
        #expect(git.asked.count == 1)
        // Nothing has come, so it was lost.
        _ = branch(at: 35)
        #expect(git.asked.count == 2)
    }

    @Test("What git says in the background is there at the next look, and stays when it is too slow again")
    func lateAnswer() {
        (git.result, git.lines) = (.timedOut, .timedOut)
        let reader = reader(head: .branch("main"))
        let status = { (second: Double) in reader.status(of: "/a", for: s, now: start + second) }
        #expect(status(0) == GitStatus(head: .branch("main")))
        update(from: 0.4, to: 3, Self.changed, .printed("3\t1\ta\n"))
        #expect(status(4) == Self.whole)
        #expect(git.directories.count == 2)
        for second in [6, 12, 28.0] { #expect(status(second) == Self.whole) }
    }

    @Test(
        "After that, git has a rest there of ten times as long, but never longer than it can have been at work",
        arguments: [(3, 33), (0.5, 5.5), (25, 275), (8 * 3600, 8 * 3600 + 250), (-3600, -3595)] as [(Double, Double)])
    func rest(end: TimeInterval, next: TimeInterval) {
        (git.result, git.lines) = (.timedOut, .timedOut)
        _ = branch(at: 0)
        update(from: 0, to: end, Self.changed, .printed(""))
        _ = branch(at: next - 0.1)
        #expect(git.asked.count == (end < 0 ? 2 : 1))
        _ = branch(at: next + 5)
        #expect(git.asked.count == 2)
    }

    @Test("In a repository that always takes all of the time, there is always something to see after the first answer")
    func largestRepository() {
        (git.result, git.lines) = (.timedOut, .timedOut)
        let reader = reader(head: .branch("main"))
        var (answers, count) = ([Double](), 0)
        // Claude Code refreshes it every ten seconds.
        for second in stride(from: 0, through: 3000, by: 10.0) {
            if let end = answers.first, end <= second {
                update(from: end - 25, to: end, Self.changed, .printed("3\t1\ta\n"))
                answers.removeFirst()
                count += 1
            }
            let status = reader.status(of: "/a", for: s, now: start + second)
            #expect(status == (count > 0 ? Self.whole : GitStatus(head: .branch("main"))), "\(second)")
            if git.asked.count > count + answers.count { answers.append(second + 25) }
        }
        #expect(count == 11)
    }

    @Test("What a refresh has got while git was at work in the background is newer, each of the two for itself")
    func newerAnswer() {
        let old = (CommandResult.printed("# branch.head main\n1 M. a\n1 M. b\n"), CommandResult.printed("9\t9\ta\n"))
        let reader = reader(head: .branch("main"))
        let status = { (second: Double) in reader.status(of: "/a", for: s, now: start + second) }
        for (index, answers) in [
            (Self.changed, .printed("3\t1\ta\n")), (Self.changed, .timedOut), (.timedOut, .printed("3\t1\ta\n")),
        ].enumerated() as EnumeratedSequence<[(CommandResult, CommandResult)]> {
            let begin = Double(index) * 1000
            (git.result, git.lines) = (.timedOut, .timedOut)
            _ = status(begin)
            // It was taken for lost, and another one has been faster.
            retry(at: begin + 1)
            (git.result, git.lines) = answers
            _ = status(begin + 6)
            update(from: begin + 1, to: begin + 8, old.0, old.1)
            let shown = status(begin + 9)
            #expect(shown?.changes == .init(staged: answers.0 == .timedOut ? 2 : 1))
            #expect(
                shown?.lines == (answers.1 == .timedOut ? .init(added: 9, removed: 9) : .init(added: 3, removed: 1)))
        }
    }

    @Test("What comes from the background while a refresh waits for git is not lost")
    func answerMeanwhile() {
        (git.result, git.lines) = (.timedOut, .timedOut)
        let reader = reader(head: .branch("main"))
        _ = reader.status(of: "/a", for: s, now: start)
        retry(at: 1)
        git.meanwhile = {
            git.meanwhile = {}
            update(from: 1, to: 5.1, Self.changed, .printed("3\t1\ta\n"))
        }
        #expect(reader.status(of: "/a", for: s, now: start + 5) == Self.whole)
    }

    @Test("When the clock was set back, what the background says then counts all the same")
    func clockSetBack() {
        (git.result, git.lines) = (.timedOut, .timedOut)
        let reader = reader(head: .branch("main"))
        _ = reader.status(of: "/a", for: s, now: start)
        update(from: -3600, to: -3597, Self.changed, .printed("3\t1\ta\n"))
        #expect(reader.status(of: "/a", for: s, now: start - 3590) == Self.whole)
    }

    @Test("The background keeps nothing that no refresh has asked for")
    func nobodyAsked() throws {
        update(from: 0, to: 1, Self.changed, .printed(""))
        #expect(try FileManager.default.contentsOfDirectory(atPath: temporary.url.path).isEmpty)
    }
}

extension CommandResult {
    fileprivate static func printed(_ text: String) -> CommandResult {
        .finished(succeeded: true, output: Array(text.utf8))
    }

    fileprivate static func onBranch(_ name: String) -> CommandResult {
        .printed("# branch.oid 1111111\n# branch.head \(name)\n")
    }
}
