import Foundation
import Testing

@testable import StatusLineKit

struct WholeFileTests {
    private let folder: TemporaryFolder
    private let file: URL

    init() throws {
        folder = try TemporaryFolder()
        file = folder.url.appending(path: "file.json")
    }

    private var names: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: folder.url.path).sorted() }
    }

    @Test("What cannot be written leaves the old file as it is")
    func failure() throws {
        try Data("old".utf8).writeWhole(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }
        #expect(throws: (any Error).self) { try Data("new".utf8).writeWhole(to: file) }
        #expect(try String(contentsOf: file, encoding: .utf8) == "old")
        #expect(try names == ["file.json"])
    }
}
