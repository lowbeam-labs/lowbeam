import Foundation
import Testing

@testable import StatusLineKit

struct AutoCompactWindowTests {
    private func size(used: Int, of window: Int) -> Int? {
        let percentage = (Double(used) * 100 / Double(window)).rounded()
        return AutoCompactWindow.size(used: used, percentage: percentage, modelWindow: 1_000_000)
    }

    @Test(
        "What Claude Code said about sessions that it compacts at 400K leads to 400K",
        arguments: zip([29_885, 30_480, 31_519], [7, 8, 8]))
    func measured(used: Int, percentage: Double) {
        #expect(AutoCompactWindow.size(used: used, percentage: percentage, modelWindow: 1_000_000) == 400_000)
    }

    /// The sizes `/autocompact` offers.
    @Test(
        "A size that was set is found, and until that is possible no other smaller one is named",
        arguments: Array(stride(from: 100_000, through: 900_000, by: 100_000)))
    func offeredSizes(window: Int) {
        let early = stride(from: 1_000, to: window / 8, by: 250).map { size(used: $0, of: window) }
        let later = stride(from: window / 8, through: window / 100 * 99, by: 250).map { size(used: $0, of: window) }
        #expect(Set(early).isSubset(of: [window, 1_000_000, nil]))
        #expect(Set(later) == [window])
    }

    @Test(
        "Any other size is found to within 2 % once half of it is used",
        arguments: [150_000, 350_000, 425_000, 967_000])
    func otherSizes(window: Int) {
        let sizes = stride(from: window / 2, through: window / 100 * 99, by: 250).map { size(used: $0, of: window) }
        #expect(sizes.allSatisfy { abs(($0 ?? 0) - window) <= window / 50 })
    }

    @Test("The model's whole window is known from 1 % on, and never taken for a smaller size")
    func wholeWindow() {
        let sizes = stride(from: 5_000, to: 995_000, by: 250).map { size(used: $0, of: 1_000_000) }
        #expect(Set(sizes) == [1_000_000])
    }

    @Test(
        "A percentage that says nothing about the size leaves it open",
        arguments: zip([0, 1_500, 410_000, 431_000, 150_000, 900_000, 450_000], [0, 0, 100, 100, 10, 60, 101]))
    func nothingToGoBy(used: Int, percentage: Double) {
        #expect(AutoCompactWindow.size(used: used, percentage: percentage, modelWindow: 1_000_000) == nil)
    }

    @Test(
        "A session is compacted before its window is full, or even earlier when somebody wants that",
        arguments: [
            (1_000_000, nil, 967_000), (400_000, nil, 367_000), (200_000, nil, 167_000), (1_000_000, 50, 500_000),
            (1_000_000, 99, 967_000), (100_000, 60, 60_000),
            // Nobody can choose a window as small as that, so nobody says what goes for it.
            (99_999, nil, nil), (32_768, 60, nil),
        ] as [(Int, Double?, Int?)])
    func start(window: Int, share: Double?, expected: Int?) {
        #expect(AutoCompact(share: share).start(in: window) == expected)
    }

    @Test(
        "The environment and the settings of Claude Code say whether it does that at all, and when",
        arguments: [
            ([:], [], AutoCompact()), ([:], [false], AutoCompact(isOn: false)), ([:], [true], AutoCompact()),
            // Of several files, the last one that says anything about it counts.
            ([:], [false, true], AutoCompact()), ([:], [true, false, nil], AutoCompact(isOn: false)),
            (["DISABLE_AUTO_COMPACT": "1"], [true], AutoCompact(isOn: false)),
            (["DISABLE_COMPACT": "true"], [], AutoCompact(isOn: false)),
            (["DISABLE_COMPACT": "0", "DISABLE_AUTO_COMPACT": ""], [], AutoCompact()),
            (["CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "70"], [], AutoCompact(share: 70)),
            (["CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "0"], [], AutoCompact()),
            (["CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "soon"], [], AutoCompact()),
        ] as [([String: String], [Bool?], AutoCompact)])
    func choice(environment: [String: String], files: [Bool?], expected: AutoCompact) throws {
        let settings = try files.map { isOn in
            let text = isOn.map { #"{"autoCompactEnabled": \#($0)}"# } ?? "{}"
            return try #require(JSONObject(parsing: Data(text.utf8)))
        }
        #expect(AutoCompact(environment: environment, settings: settings) == expected)
    }
}
