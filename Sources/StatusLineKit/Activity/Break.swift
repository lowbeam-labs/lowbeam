/// A time in which Claude had nothing to do, because it was the user's turn or because of a usage limit. In seconds
/// since 1970.
struct Break: Codable, Equatable {
    var began: Double
    var ended: Double
    /// Whether nothing else was at work, either. A command or an agent in the background can have gone on in that time.
    var isIdle: Bool

    var length: Double { ended - began }

    /// How many seconds of it lie between these moments.
    func seconds(from start: Double, to end: Double) -> Double { max(0, min(ended, end) - max(began, start)) }

    /// One with a gap to this is another one. Two questions can be open at the same time, for example.
    func joined(to former: Break) -> Break? {
        guard former.ended >= began else { return nil }
        return Break(began: min(former.began, began), ended: max(former.ended, ended), isIdle: former.isIdle && isIdle)
    }
}

extension [Break] {
    func seconds(from start: Double, to end: Double) -> Double {
        reduce(0) { $0 + $1.seconds(from: start, to: end) }
    }
}
