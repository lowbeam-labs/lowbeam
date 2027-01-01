import Foundation

/// How long the last things of one kind took, such as requests, in all sessions of this Mac.
struct DurationLog {
    struct Entry: Codable, Equatable {
        var session: String
        /// Seconds since 1970. Nil for what is over for good when it has ended.
        var began: Double?
        /// Seconds since 1970.
        var ended: Double
        var seconds: Double

        /// Whether both are about the same thing, which has gone on after one of them.
        func isSame(as other: Entry) -> Bool {
            session == other.session && began != nil && began == other.began
        }
    }

    /// Older ones say little about the way of working now.
    private static let length = 200

    /// Alone in its folder.
    let file: URL

    var entries: [Entry] {
        (try? Data(contentsOf: file))?.kept() ?? []
    }

    /// How long they took: those of one session, and those of all.
    func seconds(in session: String) -> [[Double]] {
        let entries = entries
        return [entries.filter { $0.session == session }, entries].map { $0.map(\.seconds) }
    }

    /// Sessions can add to it at the same moment, and two refreshes can have read the same end. When something has gone
    /// on after all, only its last end counts.
    func add(_ new: [Completion], of session: String) {
        guard !new.isEmpty else { return }
        _ = try? FolderLock.holding(file.deletingLastPathComponent(), patience: .milliseconds(200)) {
            let known = entries
            let new = new.map { Entry(session: session, began: $0.began, ended: $0.ended, seconds: $0.seconds) }
                .filter { !known.contains($0) }
            let others = known.filter { known in !new.contains { $0.isSame(as: known) } }
            let all = (others + new).sorted { $0.ended < $1.ended }
            guard all != known else { return }
            try JSONEncoder().encode(Array(all.suffix(Self.length))).writeWhole(to: file)
        }
    }
}
