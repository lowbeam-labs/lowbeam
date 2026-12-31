import Foundation
import Testing

@testable import StatusLineKit

struct UserFileTests {
    private let folder: TemporaryFolder
    private var file: URL { folder.url.appending(path: "files/settings.json") }
    private var backup: URL { folder.url.appending(path: "backups/one") }

    init() throws {
        folder = try TemporaryFolder()
    }

    private func write(_ text: String, to file: URL, permissions: Int = 0o644) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(
            atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: permissions])
    }

    private func text(_ file: URL) -> String? {
        (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) }
    }

    private func permissions(_ file: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    }

    @Test(
        "It keeps its permissions, and what was in it is in a backup that nobody else can read",
        arguments: [0o600, 0o644])
    func change(permissions: Int) throws {
        try write("old", to: file, permissions: permissions)
        let user = try UserFile(file)
        #expect(user.content == Data("old".utf8))
        try user.change(to: Data("new".utf8), backup: backup)
        #expect((text(file), text(backup)) == ("new", "old"))
        #expect(try self.permissions(file) == permissions)
        #expect(try self.permissions(backup) == 0o600)
        #expect(try self.permissions(backup.deletingLastPathComponent()) == 0o700)
    }

    @Test("A new one is for the user alone, and needs no backup")
    func newFile() throws {
        let user = try UserFile(file)
        #expect(user.content == nil)
        try user.change(to: Data("new".utf8), backup: backup)
        #expect(text(file) == "new")
        #expect(try permissions(file) == 0o600)
        #expect(text(backup) == nil)
    }

    @Test("A link that leads to nothing is not taken for no file: what it leads to can be there again tomorrow")
    func linkToNothing() throws {
        let volume = folder.url.resolvingSymlinksInPath().appending(path: "volume")
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: volume.appending(path: "real.json"))
        let failure = Installer.Failure.leadsNowhere(file, to: volume.appending(path: "real.json"))
        #expect(throws: failure) { try UserFile(file) }
        #expect(Installer.words(for: failure).contains("Run this again when it is there"))

        // The folder is there, and there has never been a file in it.
        try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
        try UserFile(file).change(to: Data("new".utf8), backup: nil)
        #expect(text(volume.appending(path: "real.json")) == "new")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == volume.path + "/real.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(atPath: file.path, withDestinationPath: "settings.json")
        #expect(throws: (any Error).self) { try UserFile(file) }
    }

    @Test("A link stays one, and the file that it leads to changes")
    func link() throws {
        let real = folder.url.appending(path: "elsewhere/real.json")
        try write("old", to: real)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)
        try UserFile(file).change(to: Data("new".utf8), backup: backup)
        #expect(text(real) == "new")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == real.path)
    }

    @Test("What somebody else has changed in the meantime is not lost")
    func changedMeanwhile() throws {
        try write("old", to: file)
        let user = try UserFile(file)
        try write("theirs", to: file)
        #expect(throws: Installer.Failure.hasChanged(user.file)) {
            try user.change(to: Data("new".utf8), backup: backup)
        }
        #expect(text(file) == "theirs")
        // Also when it has only just come into being, or is gone.
        try FileManager.default.removeItem(at: file)
        #expect(throws: Installer.Failure.self) { try user.change(to: Data("new".utf8), backup: backup) }
        #expect(text(file) == nil)
    }
}
