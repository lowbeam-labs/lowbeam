import Foundation

/// Small things to remember from one refresh to the next, one file each.
struct Cache {
    private struct Entry<Value: Codable>: Codable {
        var key: String
        var value: Value
    }

    static let day: TimeInterval = 24 * 60 * 60

    let folder: URL
    /// A session writes its files again and again while it is in use. So a file belongs to no session anymore when
    /// something else has changed on so many days since. They are counted because the clock can be wrong for a moment,
    /// and by that one everything would be too old.
    var lifetime = 1

    func value<Value: Codable>(for key: String) -> Value? {
        guard let data = try? Data(contentsOf: file(for: key)),
            let entry = data.kept(as: Entry<Value>.self), entry.key == key
        else { return nil }
        return entry.value
    }

    /// Written whole or not at all, because a refresh can be cancelled midway or overlap another. False when it could
    /// not be written.
    @discardableResult
    func store<Value: Codable>(_ value: Value, for key: String) -> Bool {
        let file = file(for: key)
        if !FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            removeOldFiles()
        }
        do {
            try JSONEncoder().encode(Entry(key: key, value: value)).writeWhole(to: file)
            return true
        } catch {
            return false
        }
    }

    /// Notes that something was asked for, and then asks for it: without the note, it would be asked for again at every
    /// refresh, and without the question, nobody would ever get an answer. So neither can be cancelled.
    @discardableResult
    func store<Value: Codable>(_ note: Value, for key: String, before ask: () -> Void) -> Bool {
        Cancellation.held {
            guard store(note, for: key) else { return false }
            ask()
            return true
        }
    }

    /// A folder for more than a value. It is removed like the files, once nobody has changed anything in it for too
    /// long.
    func folder(for key: String) -> URL {
        folder.appending(path: StableHash.hexadecimal(key), directoryHint: .isDirectory)
    }

    private func removeOldFiles() {
        let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        let day = { (date: Date) in (date.timeIntervalSince1970 / Self.day).rounded(.down) }
        let changes = (files ?? []).compactMap { file in
            (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                .map { (file: file, day: day($0)) }
        }
        // A day that is still to come is one on which the clock was wrong.
        let days = Set(changes.map(\.day)).filter { $0 <= day(.now) }.sorted().suffix(lifetime + 1)
        for change in changes where change.day < days.first ?? 0 {
            try? FileManager.default.removeItem(at: change.file)
        }
    }

    private func file(for key: String) -> URL {
        folder.appending(path: StableHash.hexadecimal(key) + ".json")
    }
}
