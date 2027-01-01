import Foundation
import Testing

@testable import StatusLineKit

struct SettledUpgradesTests {
    private let temporary: TemporaryFolder
    private let settled: SettledUpgrades

    init() throws {
        temporary = try TemporaryFolder()
        settled = SettledUpgrades(folder: temporary.url.appending(path: "settled"), patience: .milliseconds(50))
    }

    @Test("Each is there once, and the last two hundred are kept")
    func entries() throws {
        #expect(settled.entries.isEmpty)
        for number in [1, 2, 1] { try settled.add(.number(number)) }
        #expect(settled.entries.map(\.text) == ["thing2 helps", "thing1 helps"])
        #expect(settled.contains(.number(1)) && !settled.contains(.number(3)))
        for number in 3...203 { try settled.add(.number(number)) }
        #expect(settled.entries.count == 200)
        #expect(settled.entries.last?.text == "thing203 helps")
    }

    @Test("Whoever cannot write it down says so")
    func unwritable() throws {
        _ = try FolderLock.holding(settled.folder) {
            #expect(throws: POSIXError.self) { try settled.add(.number(1)) }
        }
        #expect(throws: (any Error).self) { try SettledUpgrades(folder: URL(filePath: "/dev/null/x")).add(.number(1)) }
        try settled.add(.number(1))
        #expect(settled.contains(.number(1)))
    }
}
