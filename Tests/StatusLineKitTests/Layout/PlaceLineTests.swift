import Foundation
import Testing

@testable import StatusLineKit

/// Where the session is, what is not committed there, and what is on its way.
struct PlaceLineTests {
    private func layout(
        _ fields: String = "", git: GitStatus? = nil, details: PullRequestDetails? = nil
    ) throws -> StatusLayout {
        let input = try #require(StatusInput(json: Data(#"{"cwd": "/a"\#(fields)}"#.utf8)))
        return StatusLayout(
            input: input, git: git, pullRequestDetails: details, now: Scenario.now.timeIntervalSince1970,
            calendar: Scenario.calendar)
    }

    private func text(_ line: LineLayout, columns: Int = 200) -> String {
        line.line(columns: columns).text
    }

    private static let main = GitStatus.Head.branch("main")

    // MARK: The branch

    @Test(
        "The branch says what is not committed, and how far it is from the one on the server",
        arguments: zip(
            [
                GitStatus(head: main, changes: .init(), lines: .init(), ahead: 0, behind: 0), .init(head: main),
                .init(head: main, changes: .init(unstaged: 1), ahead: 0, behind: 0),
                .init(
                    head: main, changes: .init(staged: 5, unstaged: 1012, added: 1003, deleted: 1),
                    lines: .init(added: 21_200, removed: 48), ahead: 2, behind: 4),
                .init(head: main, changes: .init(), ahead: 2),
                .init(head: main, changes: .init(staged: 1, added: 1), lines: .init(added: 1)),
                .init(head: main, changes: .init(unstaged: 2, deleted: 2), lines: .init(removed: 7)),
                .init(head: main, changes: .init(staged: 2, unstaged: 1, conflicts: 3), lines: .init(), behind: 1),
                .init(head: .detached(commit: "3f9c2e1"), changes: .init(conflicts: 1)), .init(head: main, ahead: 3),
            ],
            [
                "main – everything committed", "main", "main – 1 unstaged",
                "main – 5 staged, 1,012 unstaged, +1,003 −1 files, +21,200 −48 lines not committed, "
                    + "2 commits not pushed, 4 commits not pulled",
                "main – everything committed, 2 commits not pushed", "main – 1 staged, +1 file, +1 line not committed",
                "main – 2 unstaged, −2 files, −7 lines not committed",
                "main – 3 in conflict, 2 staged, 1 unstaged, 1 commit not pulled",
                "detached at 3f9c2e1 – 1 in conflict", "main – 3 commits not pushed",
            ]))
    func branch(git: GitStatus, expected: String) throws {
        #expect(text(try layout(git: git).place(withPullRequest: false)) == "📁 a  🌿 " + expected)
    }

    @Test("What was added and what was taken away have colors of their own, and so has how something stands")
    func colors() throws {
        let git = GitStatus(
            head: Self.main, changes: .init(staged: 5, unstaged: 8, added: 3, deleted: 1, conflicts: 2),
            lines: .init(added: 212, removed: 48), ahead: 2, behind: 4)
        let runs = try layout(git: git).place(withPullRequest: false).line(columns: 200).runs
        let tones = Dictionary(runs.map { ($0.text, $0.tone) }) { $1 }
        #expect(
            tones.filter { ![.label, .quiet, .branch].contains($0.value) } == [
                "2 in conflict": .state(.critical), "5 staged": .state(.good), "8 unstaged": .state(.warning),
                "+3": .added, "−1": .removed, "+212": .added, "−48": .removed, "2 commits not pushed": .state(.good),
                "4 commits not pulled": .state(.critical),
            ])
        let clean = try layout(git: .init(head: Self.main, changes: .init())).place(withPullRequest: false)
        #expect(clean.left.last?.runs == [Run("everything committed", .state(.good))])
    }

    @Test("In a narrow window words leave first, then details and the model, and at last a star stands for the files")
    func narrowBranch() throws {
        let git = GitStatus(
            head: Self.main, changes: .init(staged: 5, unstaged: 8, added: 3), lines: .init(added: 212), ahead: 2,
            behind: 4)
        let line = try layout(#", "model": {"display_name": "Opus"}"#, git: git).place(withPullRequest: false)
        let wide = (75...180).map { text(line, columns: $0) }
        #expect(wide.allSatisfy { $0.contains("main – 5 staged, 8 unstaged, ") && $0.contains("not pulled   ") })
        #expect(wide.allSatisfy { $0.hasSuffix("  🧠 Opus") })
        let parts = [", 2 not pushed", "+212 lines", "+3 files", "+212 lines not committed", ", 2 commits not pushed"]
        let first = try parts.map { part in try #require(wide.firstIndex { $0.contains(part) }) }
        #expect(first[0] > 0 && zip(first, first.dropFirst()).allSatisfy(<))
        #expect(text(line, columns: 74) == "📁 a  🌿 main – 5 staged, 8 unstaged, 2 not pushed, 4 not pulled")
        #expect(text(line, columns: 50) == "📁 a  🌿 main – 5 staged, 8 unstaged, 4 not pulled")
        #expect(text(line, columns: 49) == "📁 a  🌿 main*, 4 not pulled")
        #expect(text(line, columns: 27) == "📁 a  🌿 main*")
        // Whichever form it has, what comes first is set apart from the name.
        let pushed = try layout(git: .init(head: Self.main, ahead: 2, behind: 4)).place(withPullRequest: false)
        #expect(text(pushed, columns: 58) == "📁 a  🌿 main – 2 commits not pushed, 4 commits not pulled")
        #expect(text(pushed, columns: 57) == "📁 a  🌿 main – 2 not pushed, 4 not pulled")
        // It goes by what is still to be done.
        let star = { (changes: GitStatus.Changes) in
            try layout(git: .init(head: Self.main, changes: changes)).place(withPullRequest: false).line(columns: 16)
                .runs.last
        }
        #expect(try star(.init(staged: 1, unstaged: 1)) == Run("*", .state(.warning)))
        #expect(try star(.init(staged: 1)) == Run("*", .state(.good)))
    }

    // MARK: The pull request

    private static let review = #", "pr": {"number": 142, "url": "https://github.com/a/b/pull/142", "review_state": "#

    @Test(
        "A pull request says how its review stands, how large it is and whether it can be merged",
        arguments: zip(
            [
                (#""approved""#, PullRequestDetails(lines: .init(added: 1204, removed: 310))), (#""pending""#, nil),
                (#""changes_requested""#, .init(lines: .init(added: 1), hasConflicts: true)), (#""draft""#, .init()),
                ("null", .init(hasConflicts: true)), (#""merged""#, nil),
            ] as [(String, PullRequestDetails?)],
            [
                "approved, +1,204 −310 lines", "waiting for review", "changes requested, has conflicts, +1 line",
                "draft",
                "open, has conflicts", "open",
            ]))
    func pullRequest(state: (review: String, details: PullRequestDetails?), expected: String) throws {
        let line = try layout(Self.review + state.review + "}", details: state.details).pullRequest
        #expect(text(line) == "🔀 PR #142      " + expected)
        #expect(line.left[0].runs[0].link?.address == "https://github.com/a/b/pull/142")
    }

    @Test("The review has the colors that Claude Code has for it, and what keeps it from being merged is red")
    func reviewColors() throws {
        let tones = try [#""approved""#, #""pending""#, #""changes_requested""#, #""draft""#, "null"].map { review in
            try layout(Self.review + review + "}", details: .init(hasConflicts: true)).pullRequest.left.dropFirst()
                .flatMap(\.runs)
                .map(\.tone)
        }
        #expect(
            tones
                == [.state(.good), .state(.warning), .state(.critical), .quiet, .quiet].map { [$0, .state(.critical)] })
    }

    @Test(
        "Beside it stand its checks, and the icon says the same as the color",
        arguments: zip(
            [
                PullRequestDetails.Checks(passed: 14), .init(passed: 11, pending: 3),
                .init(passed: 11, failed: 2, pending: 1), .init(), nil,
            ],
            [
                Run("CI passing", .state(.good)), Run("CI running (11 of 14 done)", .state(.warning)),
                Run("CI failing (2 of 14)", .state(.critical)), nil, nil,
            ]))
    func checks(checks: PullRequestDetails.Checks?, expected: Run?) throws {
        let line = try layout(Self.review + #""approved"}"#, details: .init(checks: checks)).pullRequest
        let icons: [Tone: String] = [.state(.good): "✅ ", .state(.warning): "🟡 ", .state(.critical): "❌ "]
        let right = line.right.flatMap(\.runs)
        #expect(right.map(\.text).joined() == (expected.map { (icons[$0.tone] ?? "") + $0.text } ?? ""))
        #expect(Set(right.dropFirst().map(\.tone)) == Set([expected?.tone].compactMap(\.self)))
    }

    @Test(
        "In the line of the branch, what is wrong stands right behind its name, and what is fine follows",
        arguments: zip(
            [
                (#""approved""#, PullRequestDetails(checks: .init(passed: 14))),
                (#""pending""#, .init(checks: .init(passed: 1, pending: 3))), (#""approved""#, .init()),
                (#""approved""#, .init(checks: .init(passed: 1, failed: 2))),
                (#""approved""#, .init(hasConflicts: true)),
                (#""changes_requested""#, .init(checks: .init(failed: 2), hasConflicts: true)),
                (#""changes_requested""#, .init(checks: .init(passed: 2))), ("null", .init(checks: .init(passed: 2))),
                ("null", nil),
            ] as [(String, PullRequestDetails?)],
            [
                " approved, CI passing", " waiting for review, CI running", " approved", " CI failing, approved",
                " has conflicts, approved", " CI failing, has conflicts, changes requested",
                " changes requested, CI passing", " CI passing", "",
            ]))
    func shortPullRequest(state: (review: String, details: PullRequestDetails?), expected: String) throws {
        let line = try layout(Self.review + state.review + "}", details: state.details).place(withPullRequest: true)
        #expect(text(line) == "📁 a | 🔀 PR #142" + expected)
        #expect(line.left[1].runs[1].link?.address == "https://github.com/a/b/pull/142")
    }

    @Test("Where there is little room, a pull request leaves before the model and the branch, but not with a problem")
    func narrowPullRequest() throws {
        let git = GitStatus(head: Self.main, changes: .init(staged: 5, unstaged: 8))
        let line = { (details: PullRequestDetails, columns: Int) in
            text(
                try layout(Self.review + #""approved"}, "agent": {"name": "reviewer"}"#, git: git, details: details)
                    .place(withPullRequest: true), columns: columns)
        }
        let fine = PullRequestDetails(checks: .init(passed: 1))
        let failing = PullRequestDetails(checks: .init(failed: 1), hasConflicts: true)
        #expect(
            try line(failing, 120)
                == "📁 a  🌿 main – 5 staged, 8 unstaged | 🔀 PR #142 CI failing, has conflicts, approved | 🤖 Agent: reviewer"
        )
        #expect(try line(fine, 59) == "📁 a  🌿 main – 5 staged, 8 unstaged | 🤖 Agent: reviewer")
        #expect(try line(failing, 75) == "📁 a  🌿 main – 5 staged, 8 unstaged | 🔀 PR #142 CI failing, has conflicts")
        #expect(try line(failing, 74) == "📁 a  🌿 main* | 🔀 PR #142 CI failing, has conflicts")
        #expect(try line(failing, 53) == "📁 a  🌿 main* | 🔀 PR #142 CI failing, has conflicts")
        #expect(try line(failing, 52) == "📁 a  🌿 main* | 🔀 PR #142 CI failing")
        #expect(try line(failing, 38) == "📁 a  🌿 main* | 🔀 PR #142 CI failing")
        #expect(try line(failing, 37) == "📁 a  🌿 main*")
        #expect(try text(layout().place(withPullRequest: true)) == "📁 a")
        #expect(try layout().pullRequest.isEmpty)
    }

    @Test("Of a merge request on GitLab, Claude Code only says whether it can be merged")
    func mergeRequests() throws {
        let runs = { (review: String) in
            try layout(#", "pr": {"number": 7, "kind": "mr", "review_state": "\#(review)"}"#).pullRequest.left[1].runs
        }
        #expect(try runs("approved") == [Run("can be merged", .state(.good))])
        #expect(try runs("pending") == [Run("cannot be merged yet", .state(.warning))])
        #expect(try runs("draft") == [Run("draft", .quiet)])
    }

    @Test("Where there is little room, failed checks stay longer than the review, and that longer than what is fine")
    func narrowChecks() throws {
        let narrowest = { (checks: PullRequestDetails.Checks, words: String) in
            let details = PullRequestDetails(checks: checks, lines: .init(added: 1204, removed: 310))
            let line = try layout(Self.review + #""pending"}"#, details: details).pullRequest
            return (20...120).first { text(line, columns: $0).contains(words) } ?? .max
        }
        let (failed, fine) = (PullRequestDetails.Checks(passed: 1, failed: 1), PullRequestDetails.Checks(passed: 2))
        #expect(try narrowest(failed, "CI failing") < narrowest(failed, "waiting for review"))
        #expect(try narrowest(failed, "waiting for review") < narrowest(failed, "+1,204"))
        #expect(try narrowest(fine, "waiting for review") < narrowest(fine, "CI passing"))
        // Beside each other or not, it is said once.
        let line = try layout(Self.review + #""pending"}"#, details: .init(checks: failed)).pullRequest
        #expect((30...160).allSatisfy { text(line, columns: $0).components(separatedBy: "CI failing").count == 2 })
    }
}
