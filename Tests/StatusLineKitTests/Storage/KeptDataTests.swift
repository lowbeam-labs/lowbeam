import Foundation
import Testing

@testable import StatusLineKit

struct KeptDataTests {
    private struct Kept: Codable {
        var text: String
        var number: Double
        var isSo = true
    }

    @Test(
        "A file with a number that cannot be true is a damaged one, and digits in a text are no number",
        arguments: [
            ("a", "999999999999999", true), ("a", "1000000000000000", false), ("a", "-1000000000000000", false),
            ("a", "1e+300", false), ("a", "1e-300", true), ("a", "0.33333333333333331", true),
            ("a", #"99999999,"more":99999999"#, true),
            ("4111111111111111", "1798744775.788761", true), (#"\" 4111111111111111 1e99 \\"#, "7", true),
            (#"\" \\"#, "1000000000000000", false),
        ])
    func numbers(text: String, number: String, isBelieved: Bool) throws {
        let json = #"{"text":"\#(text)","number":\#(number),"isSo":true}"#
        #expect((Data(json.utf8).kept(as: Kept.self) != nil) == isBelieved)
    }

    @Test(
        "What is no JSON, or something else than expected, says nothing", arguments: ["", "{", "[]", #"{"text": 1}"#])
    func others(text: String) {
        #expect(Data(text.utf8).kept(as: Kept.self) == nil)
    }
}
