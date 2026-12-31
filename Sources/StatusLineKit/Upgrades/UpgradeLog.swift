import Foundation

/// What was found for one codebase so far, or for the setup of the user in general.
struct UpgradeLog {
    struct Find: Codable, Equatable {
        /// One sentence, which begins with the name of the thing.
        var text: String
        var name: String
        /// What in this codebase it is for.
        var why: String
        /// The entry in the lists that proves that there is such a thing.
        var item: RadarItem
        var at: Date
        /// Whether the user has set it up, or does not want it.
        var isSettled = false

        /// The same without anything that is more than text, because any program of the user can have written into the
        /// file. Nil when nothing is left to show.
        fileprivate var cleaned: Find? {
            guard let text = text.displayable else { return nil }
            var find = self
            find.text = text
            find.name = name.displayable ?? ""
            find.why = why.displayable ?? ""
            find.item.source = item.source.displayable ?? ""
            find.item.text = item.text.displayable ?? ""
            return find
        }
    }

    struct Look: Codable, Equatable {
        var at: Date
        /// How many looks in a row have come to nothing.
        var failures: Int
        /// Whether the last one has cost something all the same.
        var wasPaid: Bool?
    }

    /// Everything in the log at one moment. Whoever wants to know more than one thing reads it once.
    struct State: Codable {
        /// The newest last.
        fileprivate(set) var finds: [Find] = []
        fileprivate(set) var look: Look?

        /// The one that is shown.
        func current(at now: Date) -> Find? {
            finds.last.flatMap { $0.isSettled || now.isOver(UpgradeLog.lifetime, since: $0.at) ? nil : $0.cleaned }
        }

        func isDue(now: Date) -> Bool {
            guard let look else { return true }
            guard look.failures == 0 else {
                // What costs something does not come more often than a find would.
                let wait = UpgradeLog.patience * pow(2, Double(min(look.failures, 10) - 1))
                return now.isOver(look.wasPaid == true ? max(wait, UpgradeLog.rhythm) : wait, since: look.at)
            }
            return current(at: now) == nil || now.isOver(UpgradeLog.rhythm, since: look.at)
        }
    }

    /// How long a find stands before anybody looks for a better one.
    static let rhythm: TimeInterval = 6 * 60 * 60
    /// How long a find stands at most, however good it is: then it is no news to anybody.
    static let lifetime: TimeInterval = 14 * Cache.day
    /// How long to wait after a look that failed, which is twice as long after every further one.
    static let patience: TimeInterval = 30 * 60
    /// How many finds are kept, so that new ones do not repeat them.
    static let capacity = 50

    let folder: URL

    var state: State {
        (try? Data(contentsOf: file))?.kept() ?? State()
    }

    var finds: [Find] { state.finds.compactMap(\.cleaned) }
    var look: Look? { state.look }
    func current(at now: Date) -> Find? { state.current(at: now) }
    func isDue(now: Date) -> Bool { state.isDue(now: now) }

    /// Whether somebody is looking at this moment. They hold the folder until they are done.
    var isBeingWritten: Bool { FolderLock.isHeld(folder) }

    /// What was in the lists at the last look, by the IDs.
    var seen: Set<String> {
        (try? Data(contentsOf: seenFile))?.kept() ?? []
    }

    /// Every look counts as failed until it is known to be none: one that is cut off must not begin again at once.
    func begin(at now: Date) throws {
        var state = state
        state.look = Look(at: now, failures: (state.look?.failures ?? 0) + 1)
        try save(state)
    }

    /// The look has come to nothing, and has cost something.
    func markPaid() throws {
        var state = state
        state.look?.wasPaid = true
        try save(state)
    }

    /// The look is over, with a new find or with the one there was.
    func end(at now: Date, with find: Find? = nil, seen: Set<String>) throws {
        var state = state
        state.finds = (state.finds + [find].compactMap(\.self)).suffix(Self.capacity)
        state.look = Look(at: now, failures: 0)
        try JSONEncoder().encode(seen).writeWhole(to: seenFile)
        try save(state)
    }

    /// Marks what was found about an entry of the lists. If it is the one that is shown, that makes room for the next
    /// one.
    func settle(_ id: String) throws {
        var state = state
        for index in state.finds.indices where state.finds[index].item.id == id { state.finds[index].isSettled = true }
        try save(state)
    }

    private func save(_ state: State) throws {
        try JSONEncoder().encode(state).writeWhole(to: file)
    }

    private var file: URL { folder.appending(path: "upgrades.json") }
    private var seenFile: URL { folder.appending(path: "seen.json") }
}
