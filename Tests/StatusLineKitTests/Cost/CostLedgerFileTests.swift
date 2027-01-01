import Foundation
import Testing

@testable import StatusLineKit

struct CostLedgerFileTests {
    private let temporary: TemporaryFolder
    private let folder: URL
    private let file: CostLedgerFile
    private let monday = CostLedger.Day(rawValue: 20_261_221)
    private let tuesday = CostLedger.Day(rawValue: 20_261_222)

    init() throws {
        temporary = try TemporaryFolder()
        folder = temporary.url.appending(path: "ledger")
        file = CostLedgerFile(folder: folder, patience: .seconds(20))
        file.add(1, on: monday, at: 0)
    }

    /// The first look at the session, before it costs anything.
    private func begin() { _ = file.record(look(cost: 0), on: tuesday) }

    private func look(cost: Double) -> CostLedger.Look {
        .init(session: "a", cost: cost, time: 1000, duration: 10)
    }

    @Test("While another session writes, the totals are read, and the next look makes up for it")
    func busy() throws {
        begin()
        _ = file.record(look(cost: 2), on: tuesday)
        let hurried = CostLedgerFile(folder: folder, patience: .milliseconds(2))
        let meanwhile = try FolderLock.holding(folder) { hurried.record(look(cost: 5), on: tuesday) }
        #expect(meanwhile?.today == 2)
        #expect(file.record(look(cost: 5), on: tuesday).today == 5)
    }

    @Test("When it cannot be written, the sum of an account does not grow with every look, and nothing is lost")
    func fullDisk() throws {
        begin()
        var look = look(cost: 2)
        look.account = "key"
        #expect(file.record(look, on: tuesday).account?.cost == 2)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        look.cost = 7
        for _ in 1...3 { #expect(file.record(look, on: tuesday).account?.cost != 12) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        #expect(file.record(look, on: tuesday).account?.cost == 7)
        #expect(file.record(look, on: tuesday).today == 7)
        file.add(1, on: tuesday, at: 0, for: "key")
        #expect(file.record(look, on: tuesday).account?.cost == 8)
    }

    @Test("Many writers at once lose nothing")
    func contention() {
        DispatchQueue.concurrentPerform(iterations: 40) { [file, tuesday] _ in file.add(1, on: tuesday, at: 0) }
        #expect(file.record(look(cost: 0), on: tuesday).today == 40)
    }

    @Test("A damaged ledger begins anew")
    func damage() throws {
        begin()
        try Data("{".utf8).write(to: folder.appending(path: "costs.json"))
        let first = look(cost: 2)
        #expect(file.record(first, on: tuesday) == .init(month: 0, monthBegins: .moment(first.time)))
        #expect(file.record(look(cost: 3), on: .init(rawValue: 20_261_223)).today == 1)
    }

    @Test("A ledger that cannot be read right now is not taken for none, and stays")
    func unreadable() throws {
        begin()
        _ = file.record(look(cost: 2), on: tuesday)
        let path = folder.appending(path: "costs.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        #expect(file.record(look(cost: 5), on: tuesday) == .init())

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        #expect(file.record(look(cost: 5), on: tuesday).today == 5)
    }

    @Test("Whatever is recorded first says since when the ledger counts")
    func beginning() {
        let file = CostLedgerFile(folder: temporary.url.appending(path: "new"))
        file.add(3, on: tuesday, at: 1_797_900_000)
        #expect(file.record(look(cost: 0), on: tuesday) == .init(month: 3, monthBegins: .moment(1_797_900_000)))
    }

    @Test func withoutAPlaceToWriteThereAreNoTotals() {
        let file = CostLedgerFile(folder: URL(filePath: "/dev/null/ledger"))
        #expect(file.record(look(cost: 2), on: tuesday) == .init())
    }
}
