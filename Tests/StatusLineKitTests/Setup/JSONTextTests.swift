import Foundation
import Testing

@testable import StatusLineKit

struct JSONTextTests {
    private func text(_ json: String) throws -> JSONText { try #require(JSONText(Data(json.utf8))) }

    private func changed(_ json: String, _ change: (inout JSONText) -> Void) throws -> String {
        var text = try text(json)
        change(&text)
        // Whatever has changed, it can be read.
        let new = try #require(JSONText(text.data))
        return String(decoding: new.data, as: UTF8.self)
    }

    @Test(
        "Only a valid object in UTF-8 can change",
        arguments: ["[]", "{\"a\": }", "{\"a\": 1,}", "{} {}", "\u{FEFF}{\"a\": 1}"])
    func invalid(json: String) {
        #expect(JSONText(Data(json.utf8)) == nil)
    }

    @Test func otherEncodings() throws {
        #expect(JSONText(try #require(#"{"a": 1}"#.data(using: .utf16))) == nil)
        #expect(JSONText(try #require(#"{"a": 1}"#.data(using: .utf16LittleEndian))) == nil)
    }

    @Test("A new member comes last, in a line of its own and as far in as the others")
    func newMember() throws {
        let add = { (json: String) in try changed(json) { $0.set("new", to: "{\n  \"b\": 2\n}") } }
        #expect(try add("{}") == "{\n  \"new\": {\n    \"b\": 2\n  }\n}")
        #expect(try add("{ \n }\n") == "{\n  \"new\": {\n    \"b\": 2\n  }\n}\n")
        #expect(try add("{\n  \"a\": 1\n}\n") == "{\n  \"a\": 1,\n  \"new\": {\n    \"b\": 2\n  }\n}\n")
        #expect(try add("{\n\t\"a\": 1\n}") == "{\n\t\"a\": 1,\n\t\"new\": {\n\t\t\"b\": 2\n\t}\n}")
        #expect(try add("{\n    \"a\": [1]\n}") == "{\n    \"a\": [1],\n    \"new\": {\n        \"b\": 2\n    }\n}")
        #expect(
            try add("{\r\n  \"a\": 1\r\n}\r\n") == "{\r\n  \"a\": 1,\r\n  \"new\": {\r\n    \"b\": 2\r\n  }\r\n}\r\n")
        for (start, end) in [("{", "}"), ("{ ", " }")] {
            let added = try add("\(start)\"a\": 1\(end)")
            #expect(added == "\(start)\"a\": 1,\n  \"new\": {\n    \"b\": 2\n  }\n\(end)")
        }
    }

    @Test("A value takes the place of the old one, and everything else stays, however it is written")
    func newValue() throws {
        let json = "{ \"é \\\" }\" :[1, 2.50 ,{\"a\":\"]\"}],\t\"old\" : \"x\\\\\" ,\n\n\"z\":null }"
        #expect(
            try changed(json) { $0.set("old", to: "7") }
                == "{ \"é \\\" }\" :[1, 2.50 ,{\"a\":\"]\"}],\t\"old\" : 7 ,\n\n\"z\":null }")
        // A key can be written in another way, and of two with the same name the last one counts.
        #expect(try changed(#"{"\u006fld": 1}"#) { $0.set("old", to: "7") } == #"{"\u006fld": 7}"#)
        #expect(try changed(#"{"old": 1, "old": 2}"#) { $0.set("old", to: "7") } == #"{"old": 1, "old": 7}"#)
        #expect(try changed(#"{"a": {"b": 1}}"#) { $0.set("b", to: "7", in: ["a"]) } == #"{"a": {"b": 7}}"#)
        #expect(
            try changed(#"{"a": {"b": 1}, "a": {"b": 2}}"#) { $0.set("b", to: "7", in: ["a"]) }
                == #"{"a": {"b": 1}, "a": {"b": 7}}"#)
        // Where there is no such place, nothing happens.
        #expect(try changed(json) { $0.set("b", to: "7", in: ["nobody"]) } == json)
    }

    @Test("Something is put at the end of a list")
    func append() throws {
        let add = { (json: String) in try changed(json) { $0.append("{\n  \"b\": 2\n}", to: ["a"]) } }
        #expect(try add("{\"a\": []}") == "{\"a\": [\n    {\n      \"b\": 2\n    }\n  ]}")
        #expect(
            try add("{\n  \"a\": [\n    1\n  ]\n}")
                == "{\n  \"a\": [\n    1,\n    {\n      \"b\": 2\n    }\n  ]\n}")
    }

    @Test("What is taken away leaves neither its key nor its comma", arguments: ["  ", "\t"])
    func remove(space: String) throws {
        let file = { (members: [String]) in
            "{" + members.map { "\n\(space)\"\($0)\": [1, 2]" }.joined(separator: ",") + "\n}\n"
        }
        let all = file(["a", "b", "c"])
        for (key, rest) in [("a", ["b", "c"]), ("b", ["a", "c"]), ("c", ["a", "b"])] {
            #expect(try changed(all) { $0.remove(at: [.key(key)]) } == file(rest))
        }
        #expect(try changed(all) { $0.remove(at: ["d"]) } == all)
        #expect(try changed(file(["a"])) { $0.remove(at: ["a"]) } == "{}\n")
        #expect(try changed(#"{"a": [1, 2, 3]}"#) { $0.remove(at: ["a", .index(1)]) } == #"{"a": [1, 3]}"#)
        #expect(try changed(#"{"a": [1, 2, 3]}"#) { $0.remove(at: ["a", .index(3)]) } == #"{"a": [1, 2, 3]}"#)
        // Some put the comma at the beginning of the next line.
        #expect(
            try changed("{\"a\": 1, \"b\": 2\n, \"c\": 3}") { $0.remove(at: ["b"]) } == "{\"a\": 1\n, \"c\": 3}")
    }

    @Test("A value can be put back exactly as it was")
    func putBack() throws {
        let json = "{\n    \"a\": {  \"x\":1,\n  \"y\": [ ] },\n    \"b\": 2\n}"
        let old = try #require(try text(json).text(at: ["a"]))
        #expect(old == "{  \"x\":1,\n  \"y\": [ ] }")
        #expect(try text(json).text(at: ["c"]) == nil)
        let other = try changed(json) { $0.set("a", to: "{\n  \"new\": true\n}") }
        #expect(try changed(other) { $0.putBack(old, at: ["a"]) } == json)
    }
}
