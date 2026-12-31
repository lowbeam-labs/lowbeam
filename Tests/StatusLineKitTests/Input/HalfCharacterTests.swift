import Foundation
import Testing

@testable import StatusLineKit

struct HalfCharacterTests {
    @Test(
        "Half of a character becomes the sign for an unreadable one, and everything else stays as it is",
        arguments: zip(
            [
                #""Rain \ud83d""#, #""\udca1 idea""#, #""\ud83d\ud83d\udca1""#, #""\ud83d\u0041""#, #""\u0041\udca1""#,
                #""\uD83D\n""#,
                #""\ud83d\udca1 é \u00e9 \\ud83d""#, #""\\\ud83d""#, #""cut \ud8""#, #""cut \"#, "",
            ],
            [
                #""Rain \ufffd""#, #""\ufffd idea""#, #""\ufffd\ud83d\udca1""#, #""\ufffd\u0041""#, #""\u0041\ufffd""#,
                #""\ufffd\n""#,
                #""\ud83d\udca1 é \u00e9 \\ud83d""#, #""\\\ufffd""#, #""cut \ud8""#, #""cut \"#, "",
            ]))
    func replacing(json: String, expected: String) {
        #expect(String(decoding: Data(json.utf8).replacingHalfCharacters(), as: UTF8.self) == expected)
    }

    @Test("A name that was cut inside an emoji hides nothing else")
    func inTheInput() throws {
        let json = #"{"session_name": "Rain \ud83d", "model": {"display_name": "Opus"}}"#
        let input = try #require(StatusInput(json: Data(json.utf8)))
        #expect(input.sessionName == "Rain \u{FFFD}")
        #expect(input.model == "Opus")
    }
}
