import Foundation
import Testing

@testable import StatusLineKit

struct EffortLogTests {
    private let temporary: TemporaryFolder
    private let log: EffortLog
    private let today = CostLedger.Day(rawValue: 20_261_221)
    private let tomorrow = CostLedger.Day(rawValue: 20_261_222)

    init() throws {
        temporary = try TemporaryFolder()
        log = EffortLog(cache: Cache(folder: temporary.url))
    }

    private func files() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: temporary.url, includingPropertiesForKeys: nil)
    }

    @Test("Every session has the level it was set to last")
    func levels() {
        log.record("max", of: "a", on: today)
        log.record("max", of: "b", on: today)
        log.record("high", of: "a", on: today)

        #expect(log.level(of: "a") == "high")
        #expect(log.level(of: "b") == "max")
        #expect(log.level(of: "c") == nil)
    }

    @Test("A refresh writes only what is new: another level, or another day, which keeps the entry from growing old")
    func writes() throws {
        let long = Date(timeIntervalSince1970: 1_000_000)
        log.record("high", of: "a", on: today)
        let file = try #require(try files().first).path
        try FileManager.default.setAttributes([.modificationDate: long], ofItemAtPath: file)

        log.record("high", of: "a", on: today)
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date == long)

        log.record("high", of: "a", on: tomorrow)
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date != long)
        #expect(log.level(of: "a") == "high")
        #expect(try files().count == 1)
    }
}
