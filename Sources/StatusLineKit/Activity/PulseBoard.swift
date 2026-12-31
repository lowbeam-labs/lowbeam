import Foundation

/// The pulses of all sessions on this Mac, one file for each window.
struct PulseBoard {
    struct Total: Equatable {
        /// The sessions that are open, this one included. Two windows can have the same one.
        var sessions = 1
        /// Those in which something goes on.
        var working = 0
        var agentsRunning = 0
        var tokensPerMinute = 0
        var dollarsPerHour: Double?
    }

    /// An open session refreshes its status line every ten seconds. On a busy Mac that can take a good deal longer.
    static let lifetime = 90.0

    let folder: URL

    /// The last one that a process of Claude Code has given for a session.
    func pulse(of session: String, in process: Int32) -> Pulse? {
        (try? Data(contentsOf: file(of: session, in: process)))?.kept()
    }

    /// Takes the pulse of a session in one process of Claude Code, and says what all of them come to.
    func add(_ pulse: Pulse, in process: Int32) -> Total {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let own = file(of: pulse.session, in: process)
        try? JSONEncoder().encode(pulse).writeWhole(to: own)
        let pulses = [pulse] + others(than: own, at: pulse.time)
        // Each window counts what it spends itself. Everything else they know from the same files.
        let costs = pulses.compactMap(\.dollarsPerHour)
        let sessions = Dictionary(grouping: pulses, by: \.session).values
        return Total(
            sessions: sessions.count, working: sessions.count { $0.contains(where: \.isWorking) },
            agentsRunning: sessions.reduce(0) { $0 + ($1.map(\.agentsRunning).max() ?? 0) },
            tokensPerMinute: sessions.reduce(0) { $0 + ($1.map(\.tokensPerMinute).max() ?? 0) },
            dollarsPerHour: costs.isEmpty ? nil : costs.reduce(0, +))
    }

    private func others(than own: URL, at time: Double) -> [Pulse] {
        var names: [String] = []
        FolderNames.contain(in: folder.path) { name in
            if name.hasSuffix(".json"), name != own.lastPathComponent { names.append(name) }
            return false
        }
        return names.compactMap { name in
            let file = folder.appending(path: name)
            guard let pulse: Pulse = (try? Data(contentsOf: file))?.kept() else { return nil }
            let age = abs(time - pulse.time)
            if age >= Cache.day { try? FileManager.default.removeItem(at: file) }
            return age < Self.lifetime ? pulse : nil
        }
    }

    private func file(of session: String, in process: Int32) -> URL {
        folder.appending(path: StableHash.hexadecimal("\(session)\n\(process)") + ".json")
    }
}
