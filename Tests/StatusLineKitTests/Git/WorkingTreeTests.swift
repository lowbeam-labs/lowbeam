import Foundation
import Testing

@testable import StatusLineKit

struct WorkingTreeTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
        try temporary.write("ref: refs/heads/topic/rain\n", to: "main/.git/HEAD")
        try temporary.write("gitdir: ../main/.git/worktrees/fix\n", to: "fix/.git")
        try temporary.write("1234567890abcdef1234567890abcdef12345678\n", to: "main/.git/worktrees/fix/HEAD")
    }

    private func head(_ path: String) -> GitStatus.Head? {
        GitStatus.Head(around: temporary.url.appending(path: path).path)
    }

    @Test("Each working tree says where its own HEAD is, also to a folder deep inside")
    func heads() throws {
        #expect(head("main") == .branch("topic/rain"))
        #expect(head("main/.git/worktrees") == .branch("topic/rain"))
        #expect(head("fix") == .detached(commit: "1234567"))
        // Behind a link, ".." is the folder around the place that it leads to.
        try temporary.write("ref: refs/heads/wrong\n", to: "linked/HEAD")
        try temporary.write("ref: refs/heads/right\n", to: "other/HEAD")
        try temporary.write("", to: "other/deep/file")
        try FileManager.default.createSymbolicLink(
            at: temporary.url.appending(path: "linked/link"),
            withDestinationURL: temporary.url.appending(path: "other/deep"))
        try temporary.write("gitdir: link/..\n", to: "linked/.git")
        #expect(head("linked") == .branch("right"))
    }

    @Test(
        "Text that is no HEAD of git's says nothing",
        arguments: ["", "ref: refs/heads/", "ref: refs/heads/.invalid", "ref: refs/tags/v1", "1234567", "not a commit"])
    func otherText(text: String) throws {
        try temporary.write(text, to: "main/.git/HEAD")
        #expect(head("main") == nil)
    }

    @Test(
        "Outside a repository there is none, and a folder that was deleted can have no path at all",
        arguments: ["", "a/b", "/"])
    func noTree(directory: String) {
        #expect(WorkingTree(around: directory) == nil)
        #expect(head("elsewhere") == nil)
    }
}
