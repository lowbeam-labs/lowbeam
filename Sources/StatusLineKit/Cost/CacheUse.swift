/// How the conversation has used the prompt cache: https://code.claude.com/docs/en/statusline#prompt-cache-fields
struct CacheUse: Equatable {
    /// The share of all tokens sent that came from the cache.
    var hitRatio: Double
    /// How many tokens were put into it.
    var written: Int
    /// Whether they stay there for an hour, and not for five minutes.
    var isLongLived: Bool

    /// How many tokens came from it. Claude Code gives the share and what was written; the few tokens that have never
    /// been near the cache are left out. Nil when that does not say it, because everything was written earlier.
    var read: Int? {
        guard written > 0, hitRatio < 1 else { return nil }
        return Int(clamping: min(hitRatio / (1 - hitRatio) * Double(written), 1e15))
    }

    /// What the same prompts would have cost more without a cache, in US dollars. Below zero as long as it has cost
    /// more to fill the cache than it has saved.
    func savings(at price: ModelPrice) -> Double? {
        read.map { read in
            let write = isLongLived ? price.longWrite : price.shortWrite
            return (Double(read) * (price.input - price.read) - Double(written) * (write - price.input)) / 1_000_000
        }
    }
}
