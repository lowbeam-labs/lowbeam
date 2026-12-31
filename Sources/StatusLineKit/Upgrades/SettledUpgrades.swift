import Foundation

/// What the user has set up or does not want, in whatever project that was. It is not brought up again in any of them.
struct SettledUpgrades {
    struct Entry: Codable, Equatable {
        /// The ID of its entry in the lists.
        var id: String
        /// What was shown about it.
        var text: String
    }

    /// More would not fit into what somebody who looks is told.
    private static let capacity = 200

    /// Nobody else holds it for longer than a moment.
    let folder: URL
    /// How often somebody tries to get it, a millisecond apart.
    var patience = 5000

    /// The newest last.
    var entries: [Entry] {
        (try? Data(contentsOf: file))?.kept() ?? []
    }

    func contains(_ find: UpgradeLog.Find) -> Bool { entries.contains { $0.id == find.item.id } }

    func add(_ find: UpgradeLog.Find) throws {
        let isAdded: Void? = try FolderLock.holding(folder, attempts: patience) {
            let others = entries.filter { $0.id != find.item.id }
            let entries = (others + [Entry(id: find.item.id, text: find.text)]).suffix(Self.capacity)
            try JSONEncoder().encode(Array(entries)).writeWhole(to: file)
        }
        guard isAdded != nil else { throw POSIXError(.EBUSY) }
    }

    private var file: URL { folder.appending(path: "settled.json") }
}
