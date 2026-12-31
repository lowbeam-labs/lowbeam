import Testing

@testable import StatusLineKit

struct SessionReferenceTests {
    @Test(
        "It comes out of the arguments of a program as it went in",
        arguments: [
            SessionReference(session: "a", transcript: "/b c.jsonl", start: "/d"),
            SessionReference(session: "a", start: "/d"), SessionReference(transcript: "/b", start: nil),
        ])
    func roundTrip(reference: SessionReference) {
        #expect(SessionReference(arguments: reference.arguments) == reference)
    }

    @Test("Whoever starts something by hand names no session")
    func byHand() {
        #expect(SessionReference(arguments: []).isEmpty)
        #expect(SessionReference(arguments: ["", "/b", ""]).isEmpty)
        #expect(!SessionReference(arguments: ["a"]).isEmpty)
        #expect(
            SessionReference(arguments: ["a", "/b", "/c", "/d"]) == .init(session: "a", transcript: "/b", start: "/c"))
    }
}
