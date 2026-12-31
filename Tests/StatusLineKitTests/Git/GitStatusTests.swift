import Testing

@testable import StatusLineKit

struct GitStatusTests {
    private static let clean = """
        # branch.oid 3f9c2e17a4b05d68c1e2f3a4b5c6d7e8f9012345
        # branch.head main
        # branch.upstream origin/main
        # branch.ab +2 -1

        """

    @Test func aTreeWithoutChangesHasOnlyItsBranch() {
        #expect(GitStatus(porcelain: Array(Self.clean.utf8)) == status(.init()))
    }

    private func status(_ changes: GitStatus.Changes) -> GitStatus {
        GitStatus(
            head: .branch("main"), commit: "3f9c2e17a4b05d68c1e2f3a4b5c6d7e8f9012345", changes: changes, ahead: 2,
            behind: 1)
    }

    @Test(
        "A file counts as staged, as unstaged or as both, and besides that as new or as gone",
        arguments: zip(
            [
                "1 M. N... 100644 100644 100644 1111111 2222222 staged.swift",
                "1 .M N... 100644 100644 100644 1111111 1111111 modified.swift",
                "1 MM N... 100644 100644 100644 1111111 1111111 both.swift",
                "1 A. N... 000000 100644 100644 0000000 1111111 added.swift",
                "1 AM N... 000000 100644 100644 0000000 1111111 added and changed.swift",
                "1 .A N... 000000 000000 100644 0000000 0000000 announced.swift",
                "1 AD N... 000000 100644 000000 0000000 1111111 added and gone.swift",
                "1 D. N... 100644 000000 000000 1111111 0000000 removed.swift",
                "1 .D N... 100644 100644 000000 1111111 1111111 gone.swift",
                "1 .T N... 100644 100644 120000 1111111 1111111 now a link.swift",
                "2 R. N... 100644 100644 100644 1111111 1111111 R100 new.swift\told.swift",
                "2 RM N... 100644 100644 100644 1111111 1111111 R100 new.swift\told.swift",
                "2 C. N... 100644 100644 100644 1111111 1111111 C100 copy.swift\told.swift",
                "u UU N... 100644 100644 100644 100644 1111111 2222222 3333333 conflict.swift",
                #"? "untracked \346\251\237.swift""#, "? folder/", "! ignored.log",
            ],
            [
                GitStatus.Changes(staged: 1), .init(unstaged: 1), .init(staged: 1, unstaged: 1),
                .init(staged: 1, added: 1), .init(staged: 1, unstaged: 1, added: 1), .init(unstaged: 1, added: 1),
                .init(staged: 1, unstaged: 1, added: 1), .init(staged: 1, deleted: 1), .init(unstaged: 1, deleted: 1),
                .init(unstaged: 1), .init(staged: 1), .init(staged: 1, unstaged: 1), .init(staged: 1, added: 1),
                .init(conflicts: 1), .init(unstaged: 1, added: 1), .init(unstaged: 1, added: 1), .init(),
            ]))
    func changes(line: String, expected: GitStatus.Changes) {
        #expect(GitStatus(porcelain: Array((Self.clean + line + "\n").utf8)) == status(expected))
    }

    @Test func allFilesAddUp() {
        let lines = ["1 M. staged", "1 .M modified", "1 .D gone", "2 R. renamed", "u UU conflict", "? new", "? newer"]
        let status = GitStatus(porcelain: Array((Self.clean + lines.joined(separator: "\n")).utf8))
        #expect(status?.changes == .init(staged: 2, unstaged: 4, added: 2, deleted: 1, conflicts: 1))
    }

    @Test(
        "Reads HEAD, and without one there is no status",
        arguments: zip(
            [
                "# branch.oid 3f9c2e17a4b05d68c1e2f3a4b5c6d7e8f9012345\n# branch.head (detached)\n",
                "# branch.oid (initial)\n# branch.head 機能/x\n",
                "? file\n",
                "",
            ],
            [
                GitStatus(
                    head: .detached(commit: "3f9c2e1"), commit: "3f9c2e17a4b05d68c1e2f3a4b5c6d7e8f9012345",
                    changes: .init()),
                GitStatus(head: .branch("機能/x"), changes: .init()), nil, nil,
            ]))
    func head(output: String, expected: GitStatus?) {
        #expect(GitStatus(porcelain: Array(output.utf8)) == expected)
    }

    @Test("The last commit on the server is known when nothing here is ahead of it")
    func pushedCommit() {
        let pushed = { (ahead: Int?) in GitStatus(head: .branch("main"), commit: "c", ahead: ahead).pushedCommit }
        #expect([0, 1, nil].map(pushed) == ["c", nil, nil])
    }
}
