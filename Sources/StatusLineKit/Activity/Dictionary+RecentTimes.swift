extension [String: Double] {
    /// Notes when something was, by its ID. The oldest of more than the limit is forgotten: of some things, nobody
    /// hears that they are over.
    mutating func note(_ time: Double, for id: String, limit: Int = 100) {
        self[id] = time
        if count > limit, let oldest = self.min(by: { $0.value < $1.value }) { self[oldest.key] = nil }
    }
}
