import Foundation

/// The end of a conversation, read from the file that Claude Code keeps it in: one JSON object on each line.
struct Conversation {
    /// How many messages say what a session is about now.
    static let length = 25

    /// The beginning of a message says what it is about.
    private static let messageLength = 600
    /// Between two messages there can be a lot that tools have printed, so more of the file is read if need be.
    private static let reaches: [UInt64] = [2 << 20, 16 << 20, 64 << 20]

    /// "User: …" or "Claude: …", the newest last. None when the file cannot be read.
    private(set) var messages: [String] = []

    init(endOf file: URL) {
        guard let handle = FileHandle(readingFile: file.path), let size = try? handle.seekToEnd() else { return }
        defer { try? handle.close() }
        for reach in Self.reaches where messages.count < Self.length {
            let start = size > reach ? size - reach : 0
            guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return }
            // What starts in the middle of the file starts in the middle of a line, which is no JSON object.
            messages = Self.messages(in: data)
            if start == 0 { return }
        }
    }

    /// Whether anybody has said anything yet. That shows at the beginning of the file, so this is quick in the longest
    /// one.
    static func hasBegun(in file: URL) -> Bool {
        guard let handle = FileHandle(readingFile: file.path) else { return false }
        defer { try? handle.close() }
        let beginning = (try? handle.read(upToCount: 1 << 18)) ?? Data()
        return beginning.split(separator: UInt8(ascii: "\n")).contains { message(in: $0) != nil }
    }

    private static func messages(in data: Data) -> [String] {
        var messages: [String] = []
        for line in data.split(separator: UInt8(ascii: "\n")).reversed() where messages.count < length {
            if let message = message(in: line) { messages.append(message) }
        }
        return messages.reversed()
    }

    private static func message(in line: Data) -> String? {
        guard let entry = JSONObject(parsing: line),
            !["isSidechain", "isMeta", "isCompactSummary"].contains(where: { entry.bool($0) == true })
        else { return nil }
        let attachment = entry.object("attachment")
        let (speaker, texts): (String, [String]) =
            switch entry.string("type") {
            case "user": ("User", entry.object("message")?.textBlocks("content") ?? [])
            case "assistant": ("Claude", entry.object("message")?.textBlocks("content") ?? [])
            // What the user has sent while Claude was working.
            case "attachment" where attachment?.string("type") == "queued_command":
                ("User", attachment?.textBlocks("prompt") ?? [])
            default: ("", [])
            }
        let text = texts.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Claude Code puts what it adds itself between tags, and says so when a teammate or another session has a
        // message.
        guard !text.isEmpty, !text.hasPrefix("<"), !text.hasPrefix("Another Claude session sent a message:") else {
            return nil
        }
        return "\(speaker): \(text.prefix(messageLength))"
    }
}
