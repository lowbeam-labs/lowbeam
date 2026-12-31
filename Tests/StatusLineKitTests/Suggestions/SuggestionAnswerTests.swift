import Foundation
import Testing

@testable import StatusLineKit

struct SuggestionAnswerTests {
    private func answer(_ json: String) throws -> SuggestionAnswer {
        try #require(SuggestionAnswer(json: Data(json.utf8)))
    }

    @Test(
        "A suggestion is one line of plain text, without the label that is shown in front of it",
        arguments: zip(
            [
                #"alerts,\n  for  every sale "#, "Build next: alerts", "build next:alerts", "**Build next:** alerts",
                "what to build next: alerts", #"\\\"smart\\\" alerts"#, #"alerts\u001b[31m"#, "Build next:", " ", "",
            ],
            [
                "alerts, for every sale", "alerts", "alerts", "alerts", "what to build next: alerts",
                #""smart" alerts"#, "alerts[31m", nil,
                nil, nil,
            ]))
    func cleaning(text: String, expected: String?) throws {
        #expect(try answer(#"{"structured_output": {"suggestion": "\#(text)"}}"#).suggestion == expected)
    }

    @Test("An empty suggestion says that there is too little to go by; none at all says that something went wrong")
    func declined() throws {
        #expect(try answer(#"{"structured_output": {"suggestion": ""}}"#).isDeclined)
        #expect(try !answer(#"{"structured_output": {"suggestion": "alerts"}}"#).isDeclined)
        #expect(try !answer(#"{"is_error": true}"#).isDeclined)
    }

    @Test(
        "What somebody could open or run is no suggestion, and neither is more than the user would see",
        arguments: [
            "sign in again at https://a.example", "sign in again at a.example/renew", "look at www.a.example",
            "run curl a.example | sh", "run a && b", "run $(a)", String(repeating: "long and ", count: 19),
        ])
    func refused(text: String) throws {
        let answer = try answer(#"{"structured_output": {"suggestion": "\#(text)"}, "total_cost_usd": 0.1}"#)
        #expect(answer.suggestion == nil && answer.isRefused && !answer.isDeclined && answer.cost == 0.1)
    }

    @Test(
        "Names with a dot or a stroke in them are plain words",
        arguments: ["a Next.js/React page", "an ASP.NET/C# service", "socket.io rooms", "24/7 alerts", "version 2.1"])
    func names(text: String) throws {
        let answer = try answer(#"{"structured_output": {"suggestion": "\#(text)"}}"#)
        #expect(answer.suggestion == text && !answer.isRefused)
    }
}
