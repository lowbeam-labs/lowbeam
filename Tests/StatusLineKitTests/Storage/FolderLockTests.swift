import Foundation
import Testing

@testable import StatusLineKit

struct FolderLockTests {
    private struct Failure: Error {}

    private let temporary: TemporaryFolder
    private let folder: URL

    init() throws {
        temporary = try TemporaryFolder()
        folder = temporary.url.appending(path: "new/folder")
    }

    @Test("Only one holds the folder, and it is free again afterwards")
    func exclusion() throws {
        let second = try FolderLock.holding(folder, attempts: 1) {
            try FolderLock.holding(folder, attempts: 2) { "second" }
        }
        #expect(second == .some(nil))
        #expect(try FolderLock.holding(folder, attempts: 1) { "next" } == "next")
    }

    @Test("Anybody can see that it is held, without holding it or creating it")
    func looking() throws {
        #expect(!FolderLock.isHeld(folder))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(try FolderLock.holding(folder, attempts: 1) { FolderLock.isHeld(folder) } == true)

        let other = temporary.url.appending(path: "other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let viewer = open(other.path, O_RDONLY | O_SHLOCK | O_CLOEXEC)
        defer { close(viewer) }
        #expect(!FolderLock.isHeld(other))
    }

    @Test("Nobody waits for a folder that is free, and for one that is held no longer than they want")
    func waiting() throws {
        var announcements = 0
        FolderLock.wait(for: [folder], attempts: 60_000) { announcements += 1 }
        #expect(announcements == 0)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        for attempts in [0, 3] {
            _ = try FolderLock.holding(folder, attempts: 1) {
                FolderLock.wait(for: [folder], attempts: attempts) { announcements += 1 }
            }
        }
        #expect(announcements == 1)
    }

    @Test("It is free at once, also when programs are started all the time")
    func copies() async throws {
        let folder = folder
        let heldAfterwards = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<60 { _ = Command(["/usr/bin/true"]).run(in: "/", timeout: .seconds(20)) }
                    return 0
                }
            }
            group.addTask {
                try (0..<500).count { _ in
                    _ = try FolderLock.holding(folder, attempts: 1) { usleep(50) }
                    return FolderLock.isHeld(folder)
                }
            }
            return try await group.reduce(0, +)
        }
        #expect(heldAfterwards == 0)
    }

    @Test func anErrorFreesTheFolderToo() throws {
        #expect(throws: Failure.self) { try FolderLock.holding(folder, attempts: 1) { throw Failure() } }
        #expect(try FolderLock.holding(folder, attempts: 1) { "next" } == "next")
    }

    @Test("A folder that cannot be created or opened is an error, not one that somebody else holds")
    func unusableFolder() throws {
        #expect(throws: CocoaError.self) {
            try FolderLock.holding(URL(filePath: "/dev/null/folder"), attempts: 2) { "held" }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        #expect(throws: POSIXError.self) { try FolderLock.holding(folder, attempts: 2) { "held" } }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }
}
