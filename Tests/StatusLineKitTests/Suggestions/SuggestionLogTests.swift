import Foundation
import Testing

@testable import StatusLineKit

struct SuggestionLogTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
    }

    /// A log whose folder exists, as it does whenever a suggestion is written.
    private func log(_ path: String = "/code") throws -> SuggestionLog {
        let log = SuggestionLog(folder: temporary.url.appending(path: path))
        try FileManager.default.createDirectory(at: log.folder, withIntermediateDirectories: true)
        return log
    }

    @Test("The newest is the last")
    func order() throws {
        let log = try log("/code/app")
        #expect(log.sentences.isEmpty)
        try log.add("first")
        try log.add("second")

        #expect(try self.log("/code/app").sentences == ["first", "second"])
    }

    @Test("A run that came to nothing is on record until the next suggestion, and the last one stays all the same")
    func miss() throws {
        let log = try log()
        let time = Date(timeIntervalSince1970: 7)
        #expect(log.miss == nil)
        log.recordMiss(.failed, at: time)
        #expect(log.miss == .init(reason: .failed, at: time, count: 1))
        log.recordMiss(.failed, at: time)
        #expect(log.miss == .init(reason: .failed, at: time, count: 2))
        log.recordMiss(.tooLittle, at: time)
        #expect(log.miss == .init(reason: .tooLittle, at: time, count: 1))

        try log.add("alerts")
        #expect(log.miss == nil)
        log.recordMiss(.failed, at: time)
        #expect(log.miss == .init(reason: .failed, at: time, count: 1))
        #expect(log.sentences == ["alerts"])
        try log.add("previews")
        #expect(log.miss == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: log.folder.path) == ["suggestions.txt"])
    }

    @Test func onlyTheNewestHundredAreKept() throws {
        let log = try log("/code")
        let hundred = (1...100).map { "number \($0)\n" }.joined()
        try Data(hundred.utf8).write(to: log.folder.appending(path: "suggestions.txt"))

        try log.add("one more")

        #expect(log.sentences.count == 100)
        #expect(log.sentences.first == "number 2")
        #expect(log.sentences.last == "one more")
    }

    @Test("A file that cannot be read right now is not taken for none, and stays")
    func unreadable() throws {
        let log = try log("/code")
        try log.add("first")
        let path = log.folder.appending(path: "suggestions.txt").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        #expect(log.sentences.isEmpty)
        #expect(throws: CocoaError.self) { try log.add("second") }

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        #expect(log.sentences == ["first"])
    }

    @Test("A byte that is no text does not hide the other suggestions, or lose them")
    func damagedText() throws {
        let log = try log("/code")
        try Data([UInt8]("one\ntw".utf8) + [0xFF] + [UInt8]("\n".utf8)).write(
            to: log.folder.appending(path: "suggestions.txt"))
        try log.add("three")
        #expect(log.sentences == ["one", "tw\u{FFFD}", "three"])
    }

    @Test("Whoever edits the file, nothing in it reaches the terminal as more than text")
    func editedFile() throws {
        let log = try log("/code")
        try Data("one\r\n\n  \ntwo\u{1B}[31m\n".utf8).write(to: log.folder.appending(path: "suggestions.txt"))
        #expect(log.sentences == ["one", "two[31m"])
    }
}
