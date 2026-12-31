import Testing

@testable import StatusLineKit

struct CountTests {
    @Test(
        "Two numbers with of or a slash between them say how far something is",
        arguments: zip(
            [
                "7 of 12 findings", "**1,234** of **5,678** files read", "45/60 checks", "3 out of 4",
                "2 of the 9 tests",
                "1 of all 3 areas", "I fixed 7 of 12.", "(4/5)", "0 of 8 done", "12 of 12", "7 of 12 Findings",
                "On 3 days\n5 / 6", "7\u{A0}of\u{A0}12 files", "é7 of 12", "7 7 of 12 7", "7\nof 12 files",
            ],
            [
                (7, 12, "findings"), (1234, 5678, "files"), (45, 60, "checks"), (3, 4, ""), (2, 9, "tests"),
                (1, 3, "areas"),
                (7, 12, ""), (4, 5, ""), (0, 8, "done"), (12, 12, ""), (7, 12, "findings"),
                (5, 6, ""), (7, 12, "files"), (7, 12, ""), (7, 12, ""), (7, 12, "files"),
            ]))
    func counts(text: String, expected: (done: Int, total: Int, noun: String)) {
        #expect(
            Count.all(in: [(5, text)]) == [
                Count(time: 5, done: expected.done, total: expected.total, noun: expected.noun)
            ])
    }

    @Test(
        "Dates, shares, versions, prices and nonsense are no counts",
        arguments: [
            "12/22/2026", "2026/12/22", "50 of 100%", "3.5/4", "1.2/3.4", "$3/4", "9 of 3", "1 of 1", "of 12", "7 of",
            "7 12",
            "10:30/11:45", "99999999999999999999 of 99999999999999999999", "", "7", "7 ", "7 o'clock", "€3/4", "v1-3/4",
            "7️⃣ of 12", "12,", "1/", "٣7 of 12", ",5/6",
        ])
    func noCounts(text: String) {
        #expect(Count.all(in: [(0, text)]).isEmpty)
    }

    @Test("A text can have several, and each of many texts has its own time")
    func several() {
        let counts = Count.all(in: [(1, "7 of 12 findings are fixed, 30/40 tests pass"), (2, ""), (3, "9 of 12")])
        #expect(counts.map(\.done) == [7, 30, 9])
        #expect(counts.map(\.time) == [1, 1, 3])
        // Nobody reads the same number twice.
        #expect(Count.all(in: [(0, "2 of 3 of 12")]).map(\.total) == [3])
    }

    @Test(
        "All of the work is what Claude has said, in words that stand in the conversation",
        arguments: zip(
            [
                "7 of 12 findings", "**7 of 12** findings", " 7  of 12 findings ", "7 of 12", "8 of 12 findings",
                "12 findings", "",
            ],
            [12, 12, 12, 12, nil, nil, nil]))
    func goal(quote: String, total: Int?) {
        let messages = ["User: how far are you?", "Claude: So far **7 of 12** findings\n are fixed."]
        let goal = Goal(quote: quote, unit: "findings", messages: messages)
        #expect(goal?.total == total)
        #expect(goal?.unit == total.map { _ in "findings" })
    }

    @Test("The words for what is counted are short")
    func unit() {
        let goal = Goal(quote: "7 of 12", unit: "very important findings of the review", messages: ["7 of 12"])
        #expect(goal?.unit == "very important…")
    }

    @Test("Twelve tests are not twelve findings, but twelve without a word can be either")
    func fits() throws {
        let goal = try #require(Goal(quote: "7 of 12 findings", unit: "findings", messages: ["7 of 12 findings"]))
        let fits = ["9 of 12 findings", "9/12", "9 of 12 tests", "9 of 13 findings"].map {
            goal.fits(Count.all(in: [(0, $0)])[0])
        }
        #expect(fits == [true, true, false, false])
        let nameless = try #require(Goal(quote: "7 of 12", unit: "", messages: ["7 of 12"]))
        #expect(nameless.fits(Count(time: 0, done: 9, total: 12, noun: "tests")))
    }
}
