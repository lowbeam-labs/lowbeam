import Foundation

/// The ledger on disk, shared by every session. They take turns.
struct CostLedgerFile {
    let folder: URL
    /// How often a look tries to get its turn, a millisecond apart, before it only reads.
    var patience = 20

    private var file: URL { folder.appending(path: "costs.json") }

    /// Nothing is lost when a session only reads: its next look sees the same growth.
    func record(_ look: CostLedger.Look, on day: CostLedger.Day) -> CostLedger.Totals {
        let ledger =
            changing(CostLedger(firstDay: day, at: look.time), attempts: patience) { $0.record(look, on: day) }
            ?? (try? load())
        return ledger?.totals(on: day, of: look.account) ?? CostLedger.Totals()
    }

    /// `time` is in seconds since 1970.
    func add(_ cost: Double, on day: CostLedger.Day, at time: Double, for account: String? = nil) {
        _ = changing(CostLedger(firstDay: day, at: time), attempts: 5000) { $0.add(cost, on: day, for: account) }
    }

    /// Changes the ledger, or the new one where there is none yet.
    private func changing(
        _ new: CostLedger, attempts: Int, _ change: (inout CostLedger) -> Void
    ) -> CostLedger? {
        try? FolderLock.holding(folder, attempts: attempts) {
            let saved = try load()
            var ledger = saved ?? new
            change(&ledger)
            // Without room on the disk, what it comes to can still be said.
            if ledger != saved { try? JSONEncoder().encode(ledger).writeWhole(to: file) }
            return ledger
        }
    }

    /// Nil when there is none yet, or a damaged one.
    private func load() throws -> CostLedger? {
        try Data(contentsIfPresent: file)?.kept()
    }
}
