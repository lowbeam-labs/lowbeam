import Foundation

/// Reads whole lines out of a file that somebody is still writing to. It can have gigabytes.
enum LineReader {
    struct Part {
        var lines: Data
        /// Where the first of them begins, and where the last one ends.
        var start: UInt64
        var end: UInt64
    }

    private static let newline = UInt8(ascii: "\n")
    private static let pieceSize: UInt64 = 8 << 20

    /// The whole lines between two places. A line that is still being written is left for the next time. `isWithinLine`
    /// says that the first place may be in the middle of a line. Nil when there is no whole line.
    static func read(_ file: String, from: UInt64, to: UInt64, isWithinLine: Bool) -> Part? {
        guard let handle = FileHandle(readingFile: file) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: from)) != nil, let data = try? handle.read(upToCount: Int(to - from)),
            let last = data.lastIndex(of: newline)
        else { return nil }
        let first = isWithinLine ? (data.firstIndex(of: newline) ?? last) + 1 : data.startIndex
        guard first <= last else { return nil }
        return Part(lines: data[first...last], start: from + UInt64(first), end: from + UInt64(last) + 1)
    }

    /// Goes through a part of a file, some megabytes at a time. Both places have to be where a line begins. It ends
    /// early when the file cannot be read any further.
    static func forEachPart(of file: String, from: UInt64, to: UInt64, _ body: (Part) -> Void) {
        guard let handle = FileHandle(readingFile: file), (try? handle.seek(toOffset: from)) != nil else { return }
        defer { try? handle.close() }
        // Nobody needs these parts again soon, so they do not push anything else out of the memory.
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
        var start = from
        var rest = Data()
        var isAtEnd = false
        while !isAtEnd, start + UInt64(rest.count) < to {
            autoreleasepool {
                let left = to - start - UInt64(rest.count)
                guard let piece = try? handle.read(upToCount: Int(min(left, pieceSize))), !piece.isEmpty else {
                    isAtEnd = true
                    return
                }
                rest.append(piece)
                guard let last = rest.lastIndex(of: newline) else { return }
                let part = Part(lines: rest[...last], start: start, end: start + UInt64(last) + 1)
                body(part)
                start = part.end
                rest = Data(rest[(last + 1)...])
            }
        }
    }
}
