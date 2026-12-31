import Testing

@testable import StatusLineKit

struct TextWidthTests {
    @Test(
        "Letters, wide characters, marks and signs take the columns the system gives them",
        arguments: ["", "main", "機能", "한국어", "e\u{301}", "カ\u{3099}", "कि", "กำ", "Привет", "ﬁ", "Ａ", "[█░]…"])
    func text(text: String) {
        #expect(TextWidth.of(text) == text.columnsShown)
    }

    @Test(
        "An emoji takes two columns, whatever it is made of",
        arguments: ["📁", "⏳", "🇯🇵", "👍🏽", "❤\u{FE0F}", "1\u{FE0F}\u{20E3}"])
    func emoji(emoji: String) {
        #expect(TextWidth.of(emoji) == 2)
    }

    @Test(
        "A shortened name keeps both ends",
        arguments: zip(
            [28, 27, 13, 2, 1, 0],
            ["feature/forecasts-rain-cards", "feature/forec…ts-rain-cards", "featur…-cards", "f…", "…", ""]))
    func shortened(columns: Int, expected: String) {
        #expect("feature/forecasts-rain-cards".shortened(to: columns) == expected)
    }

    @Test(
        "A sentence is cut after a whole word",
        arguments: zip(
            [20, 19, 14, 13, 5, 1, 0],
            ["alerts for each sale", "alerts for each…", "alerts for…", "alerts for…", "aler…", "…", ""]))
    func abridged(columns: Int, expected: String) {
        #expect("alerts for each sale".abridged(to: columns) == expected)
    }

    @Test("Half a wide character is never shown", arguments: 0...20)
    func shortenedWideText(columns: Int) {
        let texts = ["機能/ログイン画面", "a機b能c 画d面e", "👍🏽🇯🇵📁❤\u{FE0F}"]
        let cut = texts.map { $0.shortened(to: columns) } + texts.map { $0.abridged(to: columns) }
        #expect(cut.allSatisfy { TextWidth.of($0) <= columns })
    }
}
