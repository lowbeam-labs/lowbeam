import Testing

@testable import StatusLineKit

struct TerminalTests {
    @Test(
        "COLUMNS counts when it is a positive number, up to a thousand",
        arguments: zip(["120", "abc", "0", "999999"], [120, 80, 80, 1000]))
    func columns(stated: String, expected: Int) {
        #expect(Terminal(environment: ["COLUMNS": stated]).columns == expected)
    }

    @Test(
        "The status line has three tenths of the window, and in a low one a little more, up to nine lines",
        arguments: zip(["21", "24", "33", "34", "4000000000000000000", "0"], [7, 9, 9, 10, 300, Int.max]))
    func lineLimit(stated: String, expected: Int) {
        #expect(Terminal(environment: ["LINES": stated]).lineLimit(chosen: nil) == expected)
    }

    @Test(
        "Whoever has chosen a height gets that, up to half of the window",
        arguments: zip(["10", "24", "60", "1", ""], [5, 12, 14, 1, 14]))
    func chosenHeight(stated: String, expected: Int) {
        #expect(Terminal(environment: ["LINES": stated]).lineLimit(chosen: 14) == expected)
    }

    @Test(
        "COLORTERM decides between 24 bits and 256 colors, and NO_COLOR overrules it unless it is empty",
        arguments: zip(
            [
                ["COLORTERM": "truecolor"], ["COLORTERM": "24bit"], ["COLORTERM": "yes"], [:],
                ["COLORTERM": "truecolor", "NO_COLOR": ""], ["COLORTERM": "truecolor", "NO_COLOR": "1"],
            ], [ANSIRenderer.ColorDepth.full, .full, .indexed, .indexed, .full, .none]))
    func depth(environment: [String: String], expected: ANSIRenderer.ColorDepth) {
        #expect(Terminal(environment: environment).depth == expected)
    }
}
