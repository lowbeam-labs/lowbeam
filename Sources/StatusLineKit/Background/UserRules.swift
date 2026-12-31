import Foundation

/// What the user wants Claude to keep in mind.
enum UserRules {
    /// As much as Claude Code itself reads of its memory.
    private static let limit = 25_000

    /// Their own CLAUDE.md, which is for every project.
    static func general(claudeFolder: URL) -> String? {
        text(of: claudeFolder.appending(path: "CLAUDE.md"))
    }

    /// What Claude has saved about the project of a conversation. It is kept beside the conversations.
    static func memory(beside transcript: String?) -> String? {
        transcript.flatMap {
            text(of: URL(filePath: $0).deletingLastPathComponent().appending(path: "memory/MEMORY.md"))
        }
    }

    private static func text(of file: URL) -> String? {
        guard let handle = FileHandle(readingFile: file.path) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit) else { return nil }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
