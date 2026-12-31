import Testing

@testable import StatusLineKit

struct TerminalQuestionTests {
    @Test(
        "Return alone means yes, what is no answer is asked for again, and nobody says yes by going away",
        arguments: zip(
            [["\n"], ["Y\n"], [" yes \n"], ["n\n"], ["NO"], ["?\n", "n\n"], ["?", "?", "?", "y"], [], ["?"]],
            [true, true, true, false, false, false, nil, nil, nil] as [Bool?]))
    func answer(lines: [String], expected: Bool?) {
        var (lines, shown) = (lines, "")
        let answer = TerminalQuestion.answer(
            to: "More?", show: { shown += $0 }, read: { lines.isEmpty ? nil : lines.removeFirst() })
        #expect(answer == expected)
        #expect(shown.hasPrefix("\nMore? [Y/n] "))
    }
}
