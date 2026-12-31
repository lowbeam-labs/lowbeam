/// Fits one line into a width. It has a left side and, where there is room for it, a right one.
struct LineLayout: Equatable {
    /// A name gives way down to this width before any segment leaves. Much shorter, and it is hard to recognize.
    private static let comfortableName = 28
    /// The same before the right side leaves.
    private static let shortName = 18
    /// How far apart the two sides are at least.
    private static let gap = 3

    var left: [Segment] = []
    /// The left side in a line without a right one, when something from there matters even so.
    var leftAlone: [Segment]?
    /// The most important segment first: the last one leaves first.
    var right: [Segment] = []
    /// What leaves it before that, first to last.
    var rightDetails: [Segment.Kind] = []
    /// What the left side gives up to make room for the right one, first to last.
    var details: [Segment.Kind] = []
    /// What else leaves when a line without a right side is still too long.
    var dropOrder: [Segment.Kind] = []

    var isEmpty: Bool { left.isEmpty && right.isEmpty }

    /// The same in words alone.
    var withoutIcons: LineLayout {
        var layout = self
        (layout.left, layout.right) = (left.map(\.withoutIcons), right.map(\.withoutIcons))
        layout.leftAlone = leftAlone?.map(\.withoutIcons)
        return layout
    }

    /// How wide the right side is, in a line of this width. It depends on nothing else, so that all right sides begin
    /// below each other and stay where they are.
    static func rightWidth(in columns: Int) -> Int { min(60, max(22, columns * 3 / 10)) }

    func line(columns: Int) -> Line {
        let rightWidth = Self.rightWidth(in: columns)
        let room = columns - rightWidth - Self.gap
        let besides = Self.segments(left, without: details, toFit: room)
        if !right.isEmpty, Self.width(of: besides, nameLimit: Self.shortName) <= room {
            return joined(Self.composed(Self.shortened(besides, toFit: room)), columns, rightWidth)
        }
        // The left side has the whole line, and when it needs less of it after all, the right one is back.
        let alone = Self.segments(leftAlone ?? left, without: details + dropOrder, toFit: columns)
        let line = Self.composed(Self.shortened(alone, toFit: columns)).clipped(to: columns)
        return !right.isEmpty && line.width <= room ? joined(line, columns, rightWidth) : line
    }

    private func joined(_ line: Line, _ columns: Int, _ rightWidth: Int) -> Line {
        let space = Run(String(repeating: " ", count: columns - rightWidth - line.width), .quiet)
        return Line(runs: line.runs + [space] + Self.composed(right(toFit: rightWidth)).clipped(to: rightWidth).runs)
    }

    /// The left side without as many of these kinds as have to leave.
    private static func segments(
        _ left: [Segment], without kinds: [Segment.Kind], toFit columns: Int
    ) -> [Segment] {
        var segments = left
        for kind in kinds where width(of: shown(segments), nameLimit: comfortableName) > columns {
            segments.removeAll { $0.kind == kind }
        }
        return shown(segments)
    }

    private func right(toFit columns: Int) -> [Segment] {
        var segments = right
        for kind in rightDetails where Self.width(of: Self.shown(segments)) > columns {
            segments.removeAll { $0.kind == kind }
        }
        while Self.width(of: Self.shown(segments)) > columns {
            let last = Self.shown(segments).last
            let rest = segments.filter { $0 != last }
            guard !Self.shown(rest).isEmpty else { break }
            segments = rest
        }
        return Self.shortened(Self.shown(segments), toFit: columns)
    }

    /// Without what only stands in for something that is still there.
    private static func shown(_ segments: [Segment]) -> [Segment] {
        segments.filter { segment in
            segment.standsInFor.map { kind in !segments.contains { $0.kind == kind } } ?? true
        }
    }

    /// Takes one column at a time from whichever flexible text is longest, so short ones stay whole.
    private static func shortened(_ segments: [Segment], toFit columns: Int) -> [Segment] {
        var segments = segments
        var excess = width(of: segments) - columns
        var widths: [Int: Int] = [:]
        for (index, segment) in segments.enumerated() {
            if let text = segment.flexible { widths[index] = TextWidth.of(segment.runs[text].text) }
        }
        while excess > 0, let longest = widths.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), longest.value > 1 {
            widths[longest.key] = longest.value - 1
            excess -= 1
        }
        for (index, width) in widths { segments[index].shorten(to: width) }
        return segments
    }

    private static func width(of segments: [Segment], nameLimit: Int = .max) -> Int {
        segments.indices.reduce(0) { sum, index in
            let segment = segments[index]
            return sum + segment.width(nameLimit: nameLimit, isFirst: index == 0)
                + (index == 0 ? 0 : TextWidth.of(segment.separator(after: segments[index - 1])))
        }
    }

    private static func composed(_ segments: [Segment]) -> Line {
        var line = Line()
        for (index, segment) in segments.enumerated() {
            let separator = index > 0 ? segment.separator(after: segments[index - 1]) : ""
            if !separator.isEmpty { line.runs.append(Run(separator, .quiet)) }
            line.runs += segment.runs
            let gap = segment.gap(isFirst: index == 0)
            if gap > 0 { line.runs.append(Run(String(repeating: " ", count: gap), .quiet)) }
        }
        return line
    }
}
