import Foundation
import Testing

@testable import StatusLineKit

struct LineReaderTests {
    private let folder: TemporaryFolder
    private let file: String

    init() throws {
        folder = try TemporaryFolder()
        file = folder.url.appending(path: "lines").path
        try Data("one\ntwo\nthree\nfo".utf8).write(to: URL(filePath: file))
    }

    private func read(_ from: UInt64, _ to: UInt64, isWithinLine: Bool = false) -> (String, UInt64, UInt64)? {
        LineReader.read(file, from: from, to: to, isWithinLine: isWithinLine).map {
            (String(decoding: $0.lines, as: UTF8.self), $0.start, $0.end)
        }
    }

    @Test("Only whole lines are read, and what is still being written is left for the next time")
    func wholeLines() throws {
        #expect(try #require(read(0, 16)) == ("one\ntwo\nthree\n", 0, 14))
        #expect(try #require(read(4, 14)) == ("two\nthree\n", 4, 14))
        #expect(read(14, 16) == nil)
        #expect(read(4, 6) == nil)
    }

    @Test("Whoever begins within a line goes on with the next one")
    func withinLine() throws {
        #expect(try #require(read(5, 16, isWithinLine: true)) == ("three\n", 8, 14))
        #expect(try #require(read(3, 16, isWithinLine: true)) == ("two\nthree\n", 4, 14))
        #expect(read(9, 16, isWithinLine: true) == nil)
        #expect(LineReader.read("/nowhere", from: 0, to: 9, isWithinLine: false) == nil)
    }

    @Test("A long file is read in pieces that end with a line, and none of it twice")
    func pieces() throws {
        let line = String(repeating: "x", count: 1_000_000) + "\n"
        let long = folder.url.appending(path: "long")
        try Data(String(repeating: line, count: 20).utf8).write(to: long)
        var parts: [LineReader.Part] = []
        LineReader.forEachPart(of: long.path, from: 1_000_001, to: 20_000_020) { parts.append($0) }
        #expect(parts.count == 3)
        #expect(parts.allSatisfy { $0.lines.count % 1_000_001 == 0 && Int($0.end - $0.start) == $0.lines.count })
        #expect(parts.first?.start == 1_000_001)
        #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.end == $1.start })
        #expect(parts.last?.end == 20_000_020)
    }

    @Test("What cannot be read is left out, and nothing hangs")
    func incomplete() {
        let ends = { (file: String, from: UInt64, to: UInt64) in
            var ends: [UInt64] = []
            LineReader.forEachPart(of: file, from: from, to: to) { ends.append($0.end) }
            return ends
        }
        #expect(ends("/nowhere", 0, 9) == [])
        #expect(ends(file, 0, 99) == [14])
        #expect(ends(file, 4, 4) == [])
        #expect(ends(file, 9, 4) == [])
        #expect(ends(file, 14, 16) == [])
    }
}
