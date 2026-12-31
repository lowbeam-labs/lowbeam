import Foundation
import Testing

@testable import StatusLineKit

struct RawLineTests {
    @Test(
        "Lines end with a line break, and empty ones are left out",
        arguments: zip(
            ["a\nbc\n", "a\nbc", "\n\na\n\nbc\n\n", "", "\n"], [["a", "bc"], ["a", "bc"], ["a", "bc"], [], []]))
    func lines(text: String, expected: [String]) {
        var lines: [String] = []
        RawLine.forEach(in: Data(text.utf8)) { lines.append(String(decoding: $0.data, as: UTF8.self)) }
        #expect(lines == expected)
    }

    @Test("A part of a longer text is read from its own beginning")
    func slice() {
        var lines: [String] = []
        RawLine.forEach(in: Data("skipped\nab\ncd\n".utf8)[8...]) {
            lines.append(String(decoding: $0.data, as: UTF8.self))
        }
        #expect(lines == ["ab", "cd"])
    }

    @Test("Finds what stands behind a mark, up to the next quotation mark")
    func text() {
        RawLine.forEach(in: Data(#"{"id":"é1","time":"","open":"rest"#.utf8)) { line in
            #expect(line.text(after: #""id":""#) == "é1")
            #expect(line.text(after: #""time":""#) == "")
            #expect(line.text(after: #""open":""#) == nil)
            #expect(line.text(after: #""none":""#) == nil)
            #expect(line.contains(#""time""#))
            #expect(!line.contains(#""times""#))
        }
    }

    @Test("What repeats itself is read one part at a time, and each only has what belongs to it")
    func parts() {
        RawLine.forEach(in: Data("before <id>a</id> <x>1</x> <id>b</id><id>c</id> <x>3</x> after".utf8)) { line in
            let parts = line.parts(from: "<id>")
            #expect(parts.map { $0.text(after: "<id>", until: "</id>") } == ["a", "b", "c"])
            #expect(parts.map { $0.text(after: "<x>", until: "</x>") } == ["1", nil, "3"])
            #expect(line.parts(from: "<none>").isEmpty)
        }
    }
}
