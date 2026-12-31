import Foundation

/// The price table, fetched again once a day.
struct PriceList {
    private struct Entry: Codable {
        var askedAt: Date
        /// When the page has last said so.
        var saidAt = Date.distantPast
        var mark: String?
        var prices: [ModelPrice] = []
    }

    static let address = "https://platform.claude.com/docs/en/about-claude/pricing.md"
    private static let key = "prices"
    /// Without a table, it is worth another try after a while.
    private static let patience: TimeInterval = 3600
    /// What the page has said longer ago than this can be wrong by now, so nobody goes by it any longer.
    private static let validity: TimeInterval = 30 * Cache.day

    var cache: Cache
    /// Has the table fetched in the background.
    var ask: () -> Void
    var download: (_ address: String, _ mark: String?) -> Download.Answer? = Download.get

    func prices(now: Date) -> [ModelPrice] {
        let entry: Entry? = cache.value(for: Self.key)
        let wait = entry.map { $0.prices.isEmpty ? Self.patience : Cache.day } ?? 0
        if entry.map({ now.isOver(wait, since: $0.askedAt) }) ?? true {
            var asked = entry ?? Entry(askedAt: now)
            asked.askedAt = now
            cache.store(asked, for: Self.key, before: ask)
        }
        return entry.flatMap { now.isOver(Self.validity, since: $0.saidAt) ? nil : $0.prices } ?? []
    }

    /// Fetches it, for the next look.
    func update(now: Date) {
        var entry: Entry = cache.value(for: Self.key) ?? Entry(askedAt: now)
        switch download(Self.address, entry.mark) {
        case .page(let page, let mark):
            let prices = ModelPrice.table(in: page)
            guard !prices.isEmpty else { return }
            entry = Entry(askedAt: now, saidAt: now, mark: mark, prices: prices)
        case .unchanged: entry.saidAt = now
        case nil: return
        }
        cache.store(entry, for: Self.key)
    }
}
