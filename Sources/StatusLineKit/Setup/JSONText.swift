import Foundation

/// The text of a JSON object in which one thing can change while every other character stays as it is. A file of the
/// user has an order, spaces and line breaks of its own.
struct JSONText {
    /// One step on the way to a value.
    enum Step: ExpressibleByStringLiteral {
        case key(String)
        case index(Int)

        init(stringLiteral key: String) { self = .key(key) }
    }

    private struct Value {
        /// From its first byte to the one behind its last.
        var range: Range<Int>
        /// What is in an object or a list. Nil for anything else.
        var items: [Item]?
    }

    private struct Item {
        /// Nil in a list.
        var key: String?
        /// Where it begins: with its key, if it has one.
        var start: Int
        var value: Value
    }

    private var bytes: [UInt8]

    /// Nil when this is no object that Claude Code could read. It takes a file with nothing in it for one without
    /// settings.
    init?(_ text: Data) {
        let isBlank = text.allSatisfy { [0x20, 0x09, 0x0A, 0x0D].contains($0) }
        let text = isBlank ? Data("{}\n".utf8) : text
        guard (try? JSONSerialization.jsonObject(with: text)) is [String: Any] else { return nil }
        bytes = Array(text)
        // Foundation also reads what is not written in UTF-8 or begins with a mark of that, and a comma behind the last
        // item.
        var reader = Reader(bytes: bytes)
        guard reader.value()?.items != nil, !reader.hasExtraComma else { return nil }
    }

    var data: Data { Data(bytes) }

    /// What it says. Of several values with the same name the last one counts, as it does for Claude Code.
    var content: [String: Any] { root.map(meaning(of:)) as? [String: Any] ?? [:] }

    private func meaning(of value: Value) -> Any {
        let text = bytes[value.range]
        guard let items = value.items else {
            return (try? JSONSerialization.jsonObject(with: Data(text), options: .fragmentsAllowed)) ?? NSNull()
        }
        if text.first == UInt8(ascii: "[") { return items.map { meaning(of: $0.value) } }
        return Dictionary(items.map { ($0.key ?? "", meaning(of: $0.value)) }) { $1 }
    }

    // MARK: Changes

    /// Puts a value where another one is, or as the last member when there is none with this key. Its text is laid out
    /// with two spaces for each level, and takes over how the file does that.
    mutating func set(_ key: String, to value: String, in path: [Step] = []) {
        guard let object = self.value(at: path) else { return }
        // Of several with the same key, the last one counts.
        if let old = object.items?.last(where: { $0.key == key }) {
            replace(old.value.range, with: laidOut(value, at: path.count + 1))
        } else {
            add("\"\(key)\": \(value)", to: object, at: path.count + 1)
        }
    }

    /// The text of a value as it stands there.
    func text(at path: [Step]) -> String? {
        value(at: path).map { String(decoding: bytes[$0.range], as: UTF8.self) }
    }

    /// Puts such a text back in the place of another value.
    mutating func putBack(_ text: String, at path: [Step]) {
        value(at: path).map { replace($0.range, with: text) }
    }

    /// Puts a value at the end of a list.
    mutating func append(_ value: String, to path: [Step]) {
        self.value(at: path).map { add(value, to: $0, at: path.count + 1) }
    }

    /// Takes a value away, and its key with it.
    mutating func remove(at path: [Step]) {
        guard let last = path.last, let parent = value(at: path.dropLast()), let items = parent.items,
            let index = Self.index(of: last, in: items)
        else { return }
        let item = items[index]
        if items.count == 1 {
            replace(parent.range.lowerBound + 1..<parent.range.upperBound - 1, with: "")
        } else if index == 0 {
            replace(item.start..<items[1].start, with: "")
        } else {
            let start = items[index - 1].value.range.upperBound
            var end = item.value.range.upperBound
            // Where everything was in one line before, the closing bracket is back in that, too.
            let closing = closing(at: path.count - 1).utf8
            if index == items.count - 1, !bytes[parent.range.lowerBound..<start].contains(0x0A),
                bytes[end...].starts(with: closing)
            {
                end += closing.count
            }
            replace(start..<end, with: "")
        }
    }

    private mutating func add(_ text: String, to parent: Value, at level: Int) {
        let line = lineBreak + String(repeating: indentation, count: level)
        let end = parent.range.upperBound - 1
        let isClosedInALineOfItsOwn = bytes[..<end].reversed().first { $0 != 0x20 && $0 != 0x09 } == 0x0A
        let closing = closing(at: level - 1)
        if let last = parent.items?.last?.value.range.upperBound {
            replace(last..<last, with: "," + line + laidOut(text, at: level) + (isClosedInALineOfItsOwn ? "" : closing))
        } else {
            replace(parent.range.lowerBound + 1..<end, with: line + laidOut(text, at: level) + closing)
        }
    }

    private mutating func replace(_ range: Range<Int>, with text: String) {
        bytes.replaceSubrange(range, with: text.utf8)
    }

    // MARK: How the file is laid out

    /// What stands before a closing bracket in a line of its own.
    private func closing(at level: Int) -> String { lineBreak + String(repeating: indentation, count: level) }

    private var lineBreak: String {
        bytes.firstIndex(of: 0x0A).map { $0 > 0 && bytes[$0 - 1] == 0x0D } == true ? "\r\n" : "\n"
    }

    /// What stands before the first member, when that is in a line of its own.
    private var indentation: String {
        guard let first = root?.items?.first?.start else { return "  " }
        let space = bytes[..<first].reversed().prefix { $0 == 0x20 || $0 == 0x09 }
        let isAtTheStart = bytes[..<(first - space.count)].last == 0x0A
        return isAtTheStart && !space.isEmpty ? String(decoding: space, as: UTF8.self) : "  "
    }

    private func laidOut(_ text: String, at level: Int) -> String {
        let lines: [Substring] = text.split(separator: "\n", omittingEmptySubsequences: false)
        let further = lines.dropFirst().map { line in
            let own = line.prefix { $0 == " " }.count / 2
            return lineBreak + String(repeating: indentation, count: level + own) + line.dropFirst(own * 2)
        }
        return lines[0] + further.joined()
    }

    // MARK: Finding a value

    private var root: Value? {
        var reader = Reader(bytes: bytes)
        return reader.value()
    }

    private func value(at path: [Step]) -> Value? {
        path.reduce(root) { value, step in
            value?.items.flatMap { items in Self.index(of: step, in: items).map { items[$0].value } }
        }
    }

    private static func index(of step: Step, in items: [Item]) -> Int? {
        switch step {
        case .key(let key): items.lastIndex { $0.key == key }
        case .index(let index): items.indices.contains(index) ? index : nil
        }
    }

    /// Goes through a valid text once.
    private struct Reader {
        var bytes: [UInt8]
        private(set) var hasExtraComma = false
        var at = 0

        private var next: UInt8? { at < bytes.count ? bytes[at] : nil }

        mutating func value() -> Value? {
            skipSpace()
            let start = at
            var items: [Item]?
            switch next {
            case UInt8(ascii: "{"): items = self.items(until: UInt8(ascii: "}"), hasKeys: true)
            case UInt8(ascii: "["): items = self.items(until: UInt8(ascii: "]"), hasKeys: false)
            case UInt8(ascii: "\""): skipString()
            default: while let byte = next, !",]} \t\r\n".utf8.contains(byte) { at += 1 }
            }
            guard at > start, at <= bytes.count else { return nil }
            return Value(range: start..<at, items: items)
        }

        private mutating func items(until end: UInt8, hasKeys: Bool) -> [Item] {
            var items: [Item] = []
            at += 1
            skipSpace()
            while let byte = next, byte != end {
                let start = at
                var key: String?
                if hasKeys {
                    skipString()
                    let name = Data(bytes[start..<min(at, bytes.count)])
                    key = (try? JSONSerialization.jsonObject(with: name, options: .fragmentsAllowed)) as? String
                    skipSpace()
                    // The colon.
                    at += 1
                }
                guard let value = value() else { break }
                items.append(Item(key: key, start: start, value: value))
                skipSpace()
                guard next == UInt8(ascii: ",") else { continue }
                at += 1
                skipSpace()
                if next == end { hasExtraComma = true }
            }
            at += 1
            return items
        }

        private mutating func skipSpace() {
            while let byte = next, " \t\r\n".utf8.contains(byte) { at += 1 }
        }

        private mutating func skipString() {
            at += 1
            while let byte = next, byte != UInt8(ascii: "\"") { at += byte == UInt8(ascii: "\\") ? 2 : 1 }
            at += 1
        }
    }
}
