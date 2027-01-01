import Foundation

/// The lists of what there is in the world of AI, kept up to date for all projects together.
struct Radar {
    private struct Page: Codable {
        var items: [RadarItem]
        var mark: String?
        var at: Date
    }

    private struct Store: Codable {
        /// By the names of their sources.
        var pages: [String: Page] = [:]
        /// When each plugin was in the list for the first time. Those of the first list have no date: they may be old.
        var firstSeen: [String: Date?] = [:]
    }

    /// How long a list is good for.
    static let freshness: TimeInterval = 3 * 60 * 60
    /// How long news and models are new.
    static let recency: TimeInterval = 30 * Cache.day
    /// How long a plugin is new.
    static let novelty: TimeInterval = 14 * Cache.day

    let folder: URL
    var download: (_ address: String, _ mark: String?) -> Download.Answer? = Download.get

    /// Has the lists as text files, and nothing else.
    var lists: URL { folder.appending(path: "lists", directoryHint: .isDirectory) }

    /// All that there is now: the newest news and models first, and of the plugins the new ones and then the popular
    /// ones. A page that cannot be had keeps its last list.
    func items(now: Date) throws -> [RadarItem] {
        // Whoever waits here waits for the very lists it needs.
        let items = try FolderLock.holding(folder, patience: .seconds(240)) {
            var store = load()
            for source in RadarSource.allCases { refresh(source, in: &store, now: now) }
            let items = Self.items(in: store, now: now)
            try JSONEncoder().encode(store).writeWhole(to: file)
            try write(items)
            return items
        }
        return items ?? Self.items(in: load(), now: now)
    }

    private var file: URL { folder.appending(path: "radar.json") }

    private func load() -> Store {
        (try? Data(contentsOf: file))?.kept() ?? Store()
    }

    private func refresh(_ source: RadarSource, in store: inout Store, now: Date) {
        let former = store.pages[source.rawValue]
        if let former, !now.isOver(Self.freshness, since: former.at) { return }
        switch download(source.address, former?.mark) {
        case .page(let page, let mark):
            let items = source.items(in: page)
            guard !items.isEmpty else { return }
            store.pages[source.rawValue] = Page(items: items, mark: mark, at: now)
            guard source == .plugins else { return }
            let names = Set(items.compactMap(\.name)).subtracting(store.firstSeen.keys)
            for name in names { store.firstSeen.updateValue(former == nil ? nil : now, forKey: name) }
        case .unchanged: store.pages[source.rawValue]?.at = now
        case nil: break
        }
    }

    private static func items(in store: Store, now: Date) -> [RadarItem] {
        let items = { (source: RadarSource) in store.pages[source.rawValue]?.items ?? [] }
        let recent = { (items: [RadarItem]) in
            items.filter { $0.date.map { now.timeIntervalSince($0) < recency } ?? false }
                .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        }
        let counts = Dictionary(items(.installs).map { ($0.name, $0.installs) }) { first, _ in first }
        let plugins = items(.plugins).map { plugin in
            var plugin = plugin
            plugin.installs = counts[plugin.name] ?? nil
            let seen = plugin.name.flatMap { store.firstSeen[$0] ?? nil }
            plugin.date = seen.flatMap { now.timeIntervalSince($0) < novelty ? $0 : nil }
            return plugin
        }
        return recent(items(.claudeCode) + items(.platform) + items(.blog))
            + plugins.sorted {
                ($0.date ?? .distantPast, $0.installs ?? 0) > ($1.date ?? .distantPast, $1.installs ?? 0)
            } + recent(items(.models))
    }

    private func write(_ items: [RadarItem]) throws {
        try FileManager.default.createDirectory(at: lists, withIntermediateDirectories: true)
        for kind in RadarItem.Kind.allCases {
            let lines = items.filter { $0.kind == kind }.map { item in
                let day = item.date?.formatted(.iso8601.year().month().day())
                let merits = [day, item.installs.map { "\(Reading.count($0)) installs" }].compactMap(\.self)
                return ([item.id] + merits + [item.source, item.text]).joined(separator: " | ") + "\n"
            }
            try Data(lines.joined().utf8).writeWhole(to: lists.appending(path: Self.name(of: kind)))
        }
    }

    static func name(of kind: RadarItem.Kind) -> String {
        switch kind {
        case .news: "news.txt"
        case .plugin: "plugins.txt"
        case .model: "models.txt"
        }
    }
}
