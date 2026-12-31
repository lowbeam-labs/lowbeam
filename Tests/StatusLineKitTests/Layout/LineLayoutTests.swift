import Testing

@testable import StatusLineKit

struct LineLayoutTests {
    private func text(_ layout: LineLayout, _ columns: Int) -> String {
        layout.line(columns: columns).text
    }

    private func segment(_ text: String, _ kind: Segment.Kind? = nil, after separator: String = "") -> Segment {
        Segment(kind, after: separator, [Run(text, .primary)])
    }

    /// 100 columns have 30 for the right side, and 67 for the left one.
    private let columns = 100

    @Test("The right side has three tenths of the line, but never less than 22 columns or more than 60")
    func rightWidth() {
        #expect(
            [0, 50, 73, 74, 100, 199, 200, 211, 1000].map(LineLayout.rightWidth) == [
                22, 22, 22, 22, 30, 59, 60, 60, 60,
            ])
    }

    @Test(
        "The right side stays where it is until the left one comes too close, and then it leaves",
        arguments: [0, 1, 66, 67, 68, 100, 101])
    func rightSide(leftWidth: Int) {
        let left = String(repeating: "x", count: leftWidth)
        let expected = leftWidth <= 67 ? left + String(repeating: " ", count: 70 - leftWidth) + "right" : left
        let layout = LineLayout(left: leftWidth == 0 ? [] : [segment(left)], right: [segment("right")])
        #expect(text(layout, columns) == String(expected.prefix(100)))
    }

    @Test("What says least on the right leaves first, and the last text that is left is cut after a word")
    func rightDetails() {
        let right = ["12345678901", "3456789012345", "too much"].map { segment($0, after: ", ") }
        #expect(text(LineLayout(right: right), columns).hasSuffix("  12345678901, 3456789012345"))
        let sentence = Segment(
            [Run("🔴 ", .primary), Run("a limit of the API was reached at night", .primary, .sentence)])
        #expect(text(LineLayout(right: [sentence, segment("more")]), columns).hasSuffix("  🔴 a limit of the API was…"))
    }

    @Test("Some things on the right leave before the last one does, in their own order, and as few as possible")
    func rightDetailsFirst() {
        let layout = { (width: Int) in
            LineLayout(
                right: [
                    segment(String(repeating: "x", count: width)), segment("edits", .edits, after: ", "),
                    segment("lookups", .lookups, after: ", "), segment("since", after: ", "),
                ], rightDetails: [.lookups, .edits])
        }
        #expect(text(layout(7), columns).hasSuffix("  xxxxxxx, edits, lookups, since"))
        #expect(text(layout(8), columns).hasSuffix("  xxxxxxxx, edits, since"))
        #expect(text(layout(16), columns).hasSuffix("x, edits, since"))
        #expect(text(layout(17), columns).hasSuffix("x, since"))
        #expect(text(layout(23), columns).hasSuffix("x, since"))
        #expect(text(layout(24), columns).hasSuffix("  " + String(repeating: "x", count: 24)))
    }

    @Test("On the right, too, something shorter can stand in for what has left")
    func shorterRightSide() {
        let layout = { (long: Int) in
            LineLayout(right: [
                segment(String(repeating: "l", count: long), .tokens), segment("short").instead(of: .tokens),
                segment("more", after: ", "),
            ])
        }
        #expect(text(layout(24), columns).hasSuffix("  " + String(repeating: "l", count: 24) + ", more"))
        #expect(text(layout(25), columns).hasSuffix("  " + String(repeating: "l", count: 25)))
        #expect(text(layout(30), columns).hasSuffix("  " + String(repeating: "l", count: 30)))
        #expect(text(layout(31), columns).hasSuffix("  short"))
    }

    @Test("The right side is never wider than it may be, whatever is in it")
    func wideRightSide() {
        let line = text(LineLayout(left: [segment("a")], right: [segment(String(repeating: "r", count: 90))]), columns)
        #expect(line == "a" + String(repeating: " ", count: 69) + String(repeating: "r", count: 30))
    }

    @Test("When the left side had to give up so much that there is room again, the right side is back")
    func rightSideIsBack() {
        let layout = LineLayout(
            left: [segment("8:45 AM"), segment(String(repeating: "x", count: 95), .basis, after: " ")],
            right: [segment("right")], dropOrder: [.basis])
        #expect(text(layout, columns) == "8:45 AM" + String(repeating: " ", count: 63) + "right")
        #expect(text(layout, 103).hasSuffix("xx"))
    }

    @Test("The left side gives up its details for the right one, and gets them back when that has left anyway")
    func details() {
        let left = { (width: Int) in
            [
                segment(String(repeating: "x", count: width)), segment("detail", .growth, after: " "),
                segment("size", .contextSize, after: " "),
            ]
        }
        let layout = {
            LineLayout(left: left($0), right: [segment("right")], details: [.growth], dropOrder: [.contextSize])
        }
        #expect(text(layout(55), columns).hasSuffix("x detail size   right"))
        #expect(text(layout(56), columns).hasSuffix("x size         right"))
        #expect(text(layout(62), columns).hasSuffix("x size   right"))
        #expect(text(layout(63), columns).hasSuffix("x detail size"))
        #expect(text(layout(89), columns).hasSuffix("x size"))
        #expect(text(layout(96), columns).hasSuffix("xx"))
    }

    @Test("Names give way before a detail leaves, and to 18 columns before the right side does")
    func names() {
        let name = Segment([Run(String(repeating: "n", count: 60), .primary, .name)])
        let layout = { (width: Int) in
            LineLayout(
                left: [name, segment(String(repeating: "x", count: width)), segment(" detail", .growth)],
                right: [segment("right")], details: [.growth])
        }
        let widthOfName = { (line: String) in line.prefix { "n…".contains($0) }.count }
        #expect(widthOfName(text(layout(32), columns)) == 28)
        #expect(text(layout(32), columns).contains("x detail   right"))
        #expect(!text(layout(33), columns).contains("detail"))
        #expect(widthOfName(text(layout(33), columns)) == 34)
        #expect(widthOfName(text(layout(49), columns)) == 18)
        #expect(text(layout(49), columns).hasSuffix("x   right"))
        #expect(text(layout(50), columns).hasSuffix("x detail"))
    }

    @Test("What stands in for something only shows when that has left")
    func standIn() {
        let layout = LineLayout(
            left: [segment("main"), segment("*").instead(of: .changes), segment(" – 12 files", .changes)],
            dropOrder: [.changes])
        #expect(text(layout, 15) == "main – 12 files")
        #expect(text(layout, 14) == "main*")
    }

    @Test("Labels at the beginning of a line are filled up to one width, and others are not")
    func labels() {
        let layout = LineLayout(
            left: [.label("💰", "Cost"), segment("$3"), .label("⏳", "Limit"), segment("4%")])
        #expect(text(layout, columns) == "💰 Cost         $3⏳ Limit 4%")
        #expect(text(layout.withoutIcons, columns) == "Cost         $3Limit 4%")
    }

    @Test("Without icons, a name that has to give way is still the one that does")
    func namesWithoutIcons() {
        let name = Segment([.icon("🌿"), Run("a-long-name-of-a-branch", .branch, .name), .icon("✅")])
        let sentence = Segment(after: " ", [.icon("💬"), Run("something is done here", .primary, .sentence)])
        let icons = LineLayout(left: [name, sentence], right: [Segment([.icon("🧠"), Run("Opus", .model)])])
        let layout = icons.withoutIcons
        #expect(!text(layout, 200).contains { "🌿✅💬🧠".contains($0) })
        #expect(text(layout, 90).hasPrefix("a-long-name-of-a-branch something is done here   "))
        #expect(text(layout, 70) == "a-long-name…f-a-branch something is done here   Opus")
        #expect(text(layout, 40) == "a-long-na…-a-branch something is done…")
    }

    @Test("Whatever the width, nothing is wider than it", arguments: 0...30)
    func narrow(columns: Int) {
        let layout = LineLayout(
            left: [.label("📊", "Context"), segment("[████]"), Segment([Run("a longer name", .primary, .name)])],
            right: [segment("right")])
        #expect(TextWidth.of(text(layout, columns)) <= columns)
    }
}
