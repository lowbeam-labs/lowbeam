/// Something that fills up: what it is, how full it is, and what that means.
struct Gauge {
    /// From here on a gauge says to act now, unless its limit resets first.
    static let criticalPercentage = 90

    private static let cells = 10

    var icon: String
    var label: String
    var percentage: Int
    /// What all of it comes to, such as "$500".
    var whole: String?
    var level: Level
    /// In which shades it shows its level.
    var shades: (Level) -> Tone = Tone.state
    /// What the percentage means, such as "compact soon" or "on track for 40%".
    var verdict: String?

    /// Sets the number apart from the words, so that the two do not read as one sentence.
    static let dash = " – "
    /// What stands before a detail about it.
    var detailSeparator: String { verdict == nil ? Self.dash : ", " }

    /// The bar can leave a line, and so can a verdict that asks for nothing.
    var segments: [Segment] {
        let tone = shades(level)
        // Only 0 % looks empty and only 100 % looks full.
        let filled = percentage == 0 ? 0 : min(max(percentage * Self.cells / 100, 1), Self.cells)
        let bar = [
            Run("[", .primary),
            Run(String(repeating: "█", count: filled), tone),
            Run(String(repeating: "░", count: Self.cells - filled), .quiet),
            Run("]", .primary),
        ]
        var segments = [
            Segment.label(icon, label),
            Segment(.bar, bar),
            Segment(after: " ", [Run("\(percentage)%", tone)]),
        ]
        if let whole { segments.append(Segment(.whole, after: " ", [Run("of \(whole)", .quiet)])) }
        if let verdict {
            segments.append(Segment(level == .good ? .outlook : nil, after: Self.dash, [Run(verdict, tone)]))
        }
        return segments
    }
}
