import Foundation
import Testing

@testable import StatusLineKit

struct ModelPriceTests {
    /// As the official page has it, with the rows around it that are not meant.
    private static let page = """
        # Pricing

        | Model | Base Input Tokens | 5m Cache Writes | 1h Cache Writes | Cache Hits & Refreshes | Output Tokens |
        | :--- | :--- | :--- | :--- | :--- | :--- |
        | Claude Opus 5.6 | $4 / MTok | $5 / MTok | $8 / MTok | $0.20 / MTok<sup>2</sup> | $20 / MTok |
        | Claude Opus 5 | $5 / MTok | $6.25 / MTok | $10 / MTok | $0.50 / MTok | $25 / MTok |
        | Claude Haiku 5.5 (up to 100,000 tokens) | $0.10 / MTok | $0.125 / MTok | $0.20 / MTok | $0.01 / MTok | $0.50 / MTok |
        | Claude Haiku 5.5 (over 100,000 tokens) | $0.50 / MTok | $0.625 / MTok | $1 / MTok | $0.05 / MTok | $2.50 / MTok |
        | Claude Opus 5.6 | $2 / MTok | $10 / MTok |
        | Code execution | $0.05 per hour | - | - | - | - |
        """

    @Test("Reads the rows of the official table that name a model and all of its prices")
    func table() {
        let table = ModelPrice.table(in: Data(Self.page.utf8))
        #expect(
            table == [
                ModelPrice(model: "claude-opus-5-6", above: 0, input: 4, shortWrite: 5, longWrite: 8, read: 0.2),
                ModelPrice(model: "claude-opus-5", above: 0, input: 5, shortWrite: 6.25, longWrite: 10, read: 0.5),
                ModelPrice(
                    model: "claude-haiku-5-5", above: 0, input: 0.1, shortWrite: 0.125, longWrite: 0.2, read: 0.01),
                ModelPrice(
                    model: "claude-haiku-5-5", above: 100_000, input: 0.5, shortWrite: 0.625, longWrite: 1, read: 0.05),
            ])
        #expect(ModelPrice.table(in: Data("<html>".utf8)).isEmpty)
    }

    @Test(
        "A model is found by its ID, whatever else is in that, and never taken for another version",
        arguments: zip(
            [
                ("claude-opus-5-6", 9), ("claude-opus-5-6[1m]", 9), ("us.anthropic.claude-opus-5-6-v1:0", 9),
                ("claude-opus-5", 9),
                ("claude-opus-5-20260401", 9), ("claude-opus-5-7", 9), ("claude-opus-5-65", 9),
                ("claude-haiku-5-5", 99_999),
                ("claude-haiku-5-5", 100_001), ("gpt", 9), ("", 9),
            ], [4, 4, 4, 5, 5, nil, nil, 0.1, 0.5, nil, nil]))
    func find(question: (id: String, tokens: Int), expected: Double?) {
        let table = ModelPrice.table(in: Data(Self.page.utf8))
        #expect(ModelPrice.find(question.id, tokens: question.tokens, in: table)?.input == expected)
    }

    @Test("What the cache has saved is what the same prompts would have cost more without it")
    func savings() throws {
        let price = ModelPrice(model: "", above: 0, input: 4, shortWrite: 5, longWrite: 8, read: 0.2)
        let use = { CacheUse(hitRatio: $0, written: 1_000_000, isLongLived: $1) }
        #expect(use(0.75, false).read == 3_000_000)
        #expect(try abs(#require(use(0.75, false).savings(at: price)) - (3 * 3.8 - 1)) < 1e-9)
        #expect(try abs(#require(use(0.75, true).savings(at: price)) - (3 * 3.8 - 4)) < 1e-9)
        // At first, it only costs more.
        #expect(try #require(use(0, true).savings(at: price)) == -4)
        #expect(use(1, true).savings(at: price) == nil)
        #expect(CacheUse(hitRatio: 0.5, written: 0, isLongLived: true).savings(at: price) == nil)
        #expect(use(1.0.nextDown, true).read == 1_000_000_000_000_000)
    }
}
