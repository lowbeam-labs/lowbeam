import Foundation
import Testing

@testable import StatusLineKit

struct PullRequestDeskTests {
    private final class Asked {
        var addresses: [String] = []
    }

    private let folder: TemporaryFolder
    private let asked = Asked()
    private let desk: PullRequestDesk
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let address = "https://github.com/a/b/pull/7"

    init() throws {
        folder = try TemporaryFolder()
        desk = PullRequestDesk(
            cache: Cache(folder: folder.url.appending(path: "cache")),
            ask: { [asked] in asked.addresses.append($0) })
    }

    private func details(
        second: Double, commit: String? = nil, in directory: String = "/app", isMergeRequest: Bool = false,
        address: String? = nil
    ) -> PullRequestDetails? {
        let link = Link(address ?? self.address)
        return desk.details(
            of: .init(number: 7, isMergeRequest: isMergeRequest, link: link), in: directory, commit: commit,
            now: start + second)
    }

    /// Lets the two commands print these texts. GitHub's program ends with an error when a check has failed.
    private func update(second: Double = 0, checks: String, view: String) {
        desk.update(address, now: start + second) { command in
            .finished(succeeded: false, output: Array((command.arguments[2] == "checks" ? checks : view).utf8))
        }
    }

    @Test(
        "Checks are counted by how they stand, and skipped ones not at all",
        arguments: zip(
            [
                #"[{"bucket": "pass"}, {"bucket": "pass"}, {"bucket": "fail"}, {"bucket": "cancel"}, {"bucket": "pending"}, {"bucket": "skipping"}]"#,
                "[]", "", "no checks reported on the 'main' branch", "{}",
            ], [PullRequestDetails.Checks(passed: 2, failed: 2, pending: 1), .init(), nil, nil, nil]))
    func checks(output: String, expected: PullRequestDetails.Checks?) {
        #expect(PullRequestDetails(checks: Data(output.utf8), view: Data()) == .init(checks: expected))
    }

    @Test(
        "The size and the conflicts are read where GitHub says them",
        arguments: zip(
            [
                #"{"additions": 226, "deletions": 79, "mergeable": "MERGEABLE", "headRefOid": "c1"}"#,
                #"{"additions": 0, "deletions": 5, "mergeable": "CONFLICTING"}"#,
                #"{"additions": 3, "mergeable": "UNKNOWN"}"#, "[]", "",
            ],
            [
                PullRequestDetails(lines: .init(added: 226, removed: 79), hasConflicts: false, commit: "c1"),
                .init(lines: .init(removed: 5), hasConflicts: true), .init(), .init(), .init(),
            ]))
    func view(output: String, expected: PullRequestDetails) {
        #expect(PullRequestDetails(checks: Data(), view: Data(output.utf8)) == expected)
    }

    @Test("It is looked up at once, with the two documented commands, and then every five minutes")
    func rhythm() {
        #expect(details(second: 0) == nil)
        #expect(details(second: 1) == nil)
        #expect(asked.addresses == [address])
        var commands: [[String]] = []
        desk.update(address, now: start + 2) { command in
            commands.append(command.arguments)
            return .finished(
                succeeded: false,
                output: Array(
                    (commands.count == 1 ? #"[{"bucket": "fail"}]"# : #"{"additions": 1, "deletions": 2}"#).utf8))
        }
        #expect(
            commands == [
                ["gh", "pr", "checks", address, "--json", "bucket"],
                ["gh", "pr", "view", address, "--json", "additions,deletions,mergeable,headRefOid"],
            ])
        let known = PullRequestDetails(checks: .init(failed: 1), lines: .init(added: 1, removed: 2))
        for second in [30, 290] { #expect(details(second: Double(second)) == known) }
        #expect(asked.addresses.count == 1)
        for second in [303, 304] { #expect(details(second: Double(second)) == known) }
        #expect(asked.addresses == [address, address])
    }

    @Test("As long as checks are running, it is looked up every minute")
    func pending() {
        _ = details(second: 0)
        update(checks: #"[{"bucket": "pending"}]"#, view: "")
        for second in [30, 59, 61, 90.0] { _ = details(second: second) }
        #expect(asked.addresses.count == 2)
    }

    @Test("A project without checks is asked for as often as one in which all are done")
    func withoutChecks() {
        _ = details(second: 0)
        update(checks: "", view: #"{"additions": 1, "deletions": 0}"#)
        for second in [290, 301.0] { _ = details(second: second) }
        #expect(asked.addresses.count == 2)
    }

    /// When it is asked for in these seconds, with a look every ten of them.
    private func questions(from begin: Double, to end: Double) -> [Double] {
        stride(from: begin, through: end, by: 10).filter { second in
            let count = asked.addresses.count
            _ = details(second: second)
            return asked.addresses.count > count
        }
    }

    @Test("Without an answer it takes longer each time until it is asked again, but never longer than fifteen minutes")
    func withoutAnswer() {
        #expect(questions(from: 0, to: 4000) == [0, 60, 180, 420, 900, 1800, 2700, 3600])
        desk.update(address, now: start + 4000) { _ in .notStarted }
        update(second: 4000, checks: "", view: "")
        #expect(questions(from: 4010, to: 5000) == [4500])
        update(second: 5000, checks: Self.passing, view: "")
        #expect(questions(from: 5010, to: 5700) == [5010, 5070, 5190, 5430])
    }

    @Test("After a night the network can come later than the first look, and then nobody waits for long")
    func morning() {
        _ = details(second: 0)
        update(checks: Self.passing, view: Self.size)
        #expect(details(second: 28_800) == nil)
        update(second: 28_801, checks: "", view: "")
        #expect(questions(from: 28_810, to: 28_860) == [28_860])
        update(second: 28_861, checks: Self.passing, view: Self.size)
        #expect(details(second: 28_870)?.checks?.passed == 1)
    }

    private static let passing = #"[{"bucket": "pass"}]"#
    private static let size = #"{"additions": 1, "deletions": 0, "mergeable": "CONFLICTING"}"#

    @Test("An error leaves what is known as it is, for an hour, and what was not said is what it was before")
    func errors() {
        _ = details(second: 0)
        update(checks: Self.passing, view: Self.size)
        let known = PullRequestDetails(checks: .init(passed: 1), lines: .init(added: 1), hasConflicts: true)
        update(second: 310, checks: "", view: "")
        desk.update(address, now: start + 320) {
            $0.arguments[2] == "view" ? .timedOut : .finished(succeeded: true, output: Array("[]".utf8))
        }
        #expect(details(second: 330) == known)
        // It is asked for as often as before.
        #expect(asked.addresses.count == 2)
        #expect(details(second: 3599) == known)
        #expect(details(second: 3601) == nil)
        update(second: 4000, checks: Self.passing, view: "")
        #expect(details(second: 4001) == PullRequestDetails(checks: .init(passed: 1)))
        update(second: 4010, checks: "", view: Self.size)
        #expect(details(second: 4011) == known)
        for view in ["", #"{"mergeable": "UNKNOWN"}"#] {
            update(second: 4020, checks: Self.passing, view: view)
            #expect(details(second: 4021) == known)
        }
        update(second: 4030, checks: "", view: #"{"additions": 2, "deletions": 0, "mergeable": "MERGEABLE"}"#)
        #expect(details(second: 4031)?.hasConflicts == false)
    }

    @Test("With a new commit there, it is looked up at once, and then every minute until all checks have begun")
    func push() {
        _ = details(second: 0, commit: "a")
        update(checks: Self.passing, view: Self.size)
        #expect(details(second: 10, commit: "a")?.checks?.passed == 1)
        // While a commit is only here, nothing changes there.
        #expect(details(second: 20)?.checks?.passed == 1)
        #expect(asked.addresses.count == 1)
        // What the checks have said was about another commit, but the rest is still right.
        #expect(details(second: 30, commit: "b") == PullRequestDetails(lines: .init(added: 1), hasConflicts: true))
        #expect(asked.addresses.count == 2)
        update(second: 31, checks: "", view: Self.size)
        for second in [40, 89.0] { #expect(details(second: second, commit: "b")?.checks == nil) }
        #expect(asked.addresses.count == 2)
        _ = details(second: 91, commit: "b")
        #expect(asked.addresses.count == 3)
        update(second: 92, checks: Self.passing, view: Self.size)
        for second in [101, 111, 121.0] { #expect(details(second: second, commit: "b")?.checks?.passed == 1) }
        #expect(asked.addresses.count == 3)
        _ = details(second: 700, commit: "b")
        update(second: 701, checks: Self.passing, view: Self.size)
        for second in [761, 990.0] { _ = details(second: second, commit: "b") }
        #expect(asked.addresses.count == 4)
    }

    /// What GitHub says when this is the last commit there.
    private func view(_ commit: String) -> String { #"{"additions": 1, "deletions": 0, "headRefOid": "\#(commit)"}"# }

    @Test("The checks of another commit do not stay, whoever has pushed the new one")
    func otherCommit() {
        _ = details(second: 0, commit: "a")
        update(checks: #"[{"bucket": "fail"}]"#, view: view("a"))
        // Nothing was said about them this time, but it is still the same commit.
        update(second: 10, checks: "", view: view("a"))
        #expect(details(second: 11, commit: "a")?.checks?.failed == 1)
        // The same when only the checks were said in between.
        update(second: 12, checks: Self.passing, view: "")
        update(second: 13, checks: "", view: view("a"))
        #expect(details(second: 14, commit: "a")?.checks == .init(passed: 1))
        // Somebody else has pushed one for which no checks run. This Mac does not know of it.
        update(second: 310, checks: "", view: view("b"))
        #expect(details(second: 311, commit: "a") == PullRequestDetails(lines: .init(added: 1), commit: "b"))
    }

    @Test("An answer about the commit before the last push says nothing about the checks of the new one")
    func lateAnswer() {
        _ = details(second: 0, commit: "a")
        update(checks: Self.passing, view: view("a"))
        _ = details(second: 20, commit: "b")
        update(second: 21, checks: Self.passing, view: view("a"))
        #expect(details(second: 22, commit: "b")?.checks == nil)
        update(second: 81, checks: #"[{"bucket": "pending"}]"#, view: view("b"))
        #expect(details(second: 82, commit: "b")?.checks?.pending == 1)
        // Later on, whatever GitHub says is newer than what this Mac knows, also when somebody has taken a commit back.
        for commit in ["c", "a"] {
            update(second: 700, checks: Self.passing, view: view(commit))
            #expect(details(second: 701, commit: "b")?.checks?.passed == 1)
        }
    }

    @Test("Of the first commit that this Mac sees, nobody knows when it came, so it is no reason to hurry")
    func firstCommit() {
        _ = details(second: 0, commit: "a")
        update(checks: Self.passing, view: view("a"))
        for second in [61, 290.0] { _ = details(second: second, commit: "a") }
        #expect(asked.addresses.count == 1)
        _ = details(second: 301, commit: "a")
        #expect(asked.addresses.count == 2)
    }

    @Test("A commit that GitHub has told of first is remembered, too, so it is known when it is taken back")
    func pushBackOfKnown() {
        _ = details(second: 0, commit: "a")
        update(checks: #"[{"bucket": "fail"}]"#, view: view("b"))
        #expect(details(second: 10, commit: "b")?.checks?.failed == 1)
        #expect(asked.addresses.count == 1)
        #expect(details(second: 20, commit: "a")?.checks == nil)
        #expect(asked.addresses.count == 2)
    }

    @Test("When somebody else pushes right after this Mac, the checks of that commit count at once")
    func pushOfOthers() {
        _ = details(second: 0, commit: "a")
        update(checks: Self.passing, view: view("a"))
        _ = details(second: 20, commit: "b")
        update(second: 81, checks: #"[{"bucket": "fail"}]"#, view: view("of a bot"))
        #expect(details(second: 82, commit: "b")?.checks?.failed == 1)
    }

    @Test("When a commit is taken back, what its checks have said goes with it")
    func pushBack() {
        _ = details(second: 0, commit: "a")
        update(checks: Self.passing, view: view("a"))
        _ = details(second: 1000, commit: "b")
        update(second: 1001, checks: #"[{"bucket": "fail"}]"#, view: view("b"))
        #expect(details(second: 1002, commit: "b")?.checks?.failed == 1)
        let count = asked.addresses.count
        #expect(details(second: 1010, commit: "a")?.checks == nil)
        #expect(asked.addresses.count == count + 1)
        // GitHub can be a moment behind.
        update(second: 1011, checks: #"[{"bucket": "fail"}]"#, view: view("b"))
        #expect(details(second: 1012, commit: "a")?.checks == nil)
        update(second: 1071, checks: Self.passing, view: view("a"))
        #expect(details(second: 1072, commit: "a")?.checks?.passed == 1)
    }

    @Test("A working tree that is behind another one takes nothing away from it, and neither do its folders")
    func otherTrees() throws {
        for name in ["one/.git", "one/sources", "two/.git"] {
            try FileManager.default.createDirectory(
                at: folder.url.appending(path: name), withIntermediateDirectories: true)
        }
        let path = { (name: String) in folder.url.appending(path: name).path }
        _ = details(second: 0, commit: "a", in: path("one"))
        update(checks: Self.passing, view: view("a"))
        _ = details(second: 10, commit: "b", in: path("one/sources"))
        update(second: 10.5, checks: Self.passing, view: view("a"))
        #expect(details(second: 10.6, commit: "b", in: path("one"))?.checks == nil)
        update(second: 11, checks: Self.passing, view: view("b"))
        #expect(asked.addresses.count == 2)
        // The first look of the other one: nobody knows yet which of the two is behind.
        #expect(details(second: 12, commit: "a", in: path("two"))?.checks == nil)
        #expect(asked.addresses.count == 3)
        update(second: 13, checks: Self.passing, view: view("b"))
        for second in [14, 24, 34.0] {
            #expect(details(second: second, commit: "a", in: path("two"))?.checks?.passed == 1)
            #expect(details(second: second + 1, commit: "b", in: path("one"))?.checks?.passed == 1)
        }
        // Once it has fetched, both know the same.
        #expect(details(second: 40, commit: "b", in: path("two"))?.checks?.passed == 1)
        #expect(asked.addresses.count == 3)
    }

    @Test("Of many working trees, not all are remembered")
    func manyTrees() {
        for tree in 0...10 { _ = details(second: Double(tree), commit: "a", in: "/\(tree)") }
        // Whether an answer is about the commit before the last one can only be told where that one is remembered.
        for (tree, isRemembered) in [("/3", false), ("/10", true)] {
            update(second: 11, checks: Self.passing, view: view("a"))
            #expect(details(second: 12, commit: "b", in: tree)?.checks == nil)
            update(second: 13, checks: Self.passing, view: view("a"))
            #expect((details(second: 14, commit: "b", in: tree)?.checks == nil) == isRemembered)
        }
    }

    @Test("Only GitHub can be asked, and only for something with an address")
    func others() {
        #expect(details(second: 0, isMergeRequest: true) == nil)
        #expect(details(second: 0, address: "ssh://x") == nil)
        #expect(asked.addresses.isEmpty)
    }
}
