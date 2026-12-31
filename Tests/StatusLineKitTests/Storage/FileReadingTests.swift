import Foundation
import Testing

@testable import StatusLineKit

/// Files that somebody else has named.
@Suite(.timeLimit(.minutes(1)))
struct FileReadingTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test("A file is read from its beginning to its end, also through a link")
    func files() throws {
        let file = folder.url.appending(path: "file")
        let link = folder.url.appending(path: "link")
        try Data("a text".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(String(ofFile: file) == "a text")
        #expect(Data(ofFile: link) == Data("a text".utf8))
        #expect(Data(ofFile: folder.url.appending(path: "nothing")) == nil)
        #expect(Data(ofFile: folder.url) == nil)
    }

    @Test("Nobody waits for somebody who writes into a pipe, wherever one stands in for a file")
    func pipes() throws {
        let pipe = folder.url.appending(path: "pipe")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        #expect(FileHandle(readingFile: pipe.path) == nil)
        #expect(Conversation(endOf: pipe).messages.isEmpty)
        #expect(!Conversation.hasBegun(in: pipe))
        #expect(LineReader.read(pipe.path, from: 0, to: 9, isWithinLine: false) == nil)
        LineReader.forEachPart(of: pipe.path, from: 0, to: 9) { _ in Issue.record("There is nothing in it.") }
        #expect(mkfifo(folder.url.appending(path: "CLAUDE.md").path, 0o600) == 0)
        #expect(UserRules.general(claudeFolder: folder.url) == nil)
        // The same for a repository.
        #expect(mkfifo(folder.url.appending(path: ".git").path, 0o600) == 0)
        #expect(GitStatus.Head(around: folder.url.path) == nil)
    }
}
