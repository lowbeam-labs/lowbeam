import Darwin
import Foundation

/// A line in the memory of somebody else. Conversations have lines with megabytes, and most of them say nothing that
/// matters here, so they are looked at before anybody takes them apart.
struct RawLine {
    let bytes: UnsafeRawBufferPointer

    static func forEach(in lines: Data, _ body: (RawLine) -> Void) {
        lines.withUnsafeBytes { bytes in
            var rest = bytes[...]
            while !rest.isEmpty {
                let line = UnsafeRawBufferPointer(rebasing: rest)
                let end = memchr(line.baseAddress, Int32(UInt8(ascii: "\n")), line.count).map {
                    offset(of: $0, in: line)
                }
                let length = end ?? line.count
                if length > 0 { body(RawLine(bytes: UnsafeRawBufferPointer(rebasing: line[..<length]))) }
                rest = rest.dropFirst(length + 1)
            }
        }
    }

    var data: Data { Data(bytes) }

    func contains(_ mark: StaticString) -> Bool { range(of: mark) != nil }

    /// What stands between a mark and the next quotation mark, or another mark.
    func text(after mark: StaticString, until end: StaticString = "\"") -> String? {
        guard let start = range(of: mark)?.upperBound, let end = range(of: end, from: start)?.lowerBound else {
            return nil
        }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    /// The parts that begin with a mark, each up to the next one.
    func parts(from mark: StaticString) -> [RawLine] {
        var starts: [Int] = []
        while let next = range(of: mark, from: starts.last.map { $0 + 1 } ?? 0) { starts.append(next.lowerBound) }
        return zip(starts, starts.dropFirst() + [bytes.count]).map { start, end in
            RawLine(bytes: UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
        }
    }

    private func range(of mark: StaticString, from start: Int = 0) -> Range<Int>? {
        let rest = UnsafeRawBufferPointer(rebasing: bytes[start...])
        return memmem(rest.baseAddress, rest.count, mark.utf8Start, mark.utf8CodeUnitCount).map {
            let place = start + Self.offset(of: $0, in: rest)
            return place..<place + mark.utf8CodeUnitCount
        }
    }

    private static func offset(of place: UnsafeMutableRawPointer, in bytes: UnsafeRawBufferPointer) -> Int {
        bytes.baseAddress.map { UnsafeRawPointer(place) - $0 } ?? 0
    }
}
