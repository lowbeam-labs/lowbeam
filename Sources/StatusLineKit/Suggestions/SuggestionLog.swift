import Foundation

/// The suggestions for one codebase or session so far: a text file with one sentence on each line, the newest last.
struct SuggestionLog {
    /// A run that came to nothing.
    struct Miss: Codable, Equatable {
        enum Reason: String, Codable {
            /// There was too little to go by.
            case tooLittle
            case failed
        }

        var reason: Reason
        var at: Date
        /// How many runs in a row have come to nothing for the same reason.
        var count = 1
    }

    /// What the user has built or does not want, and since when.
    struct Settled: Codable, Equatable {
        var sentence: String
        var at: Date
    }

    /// How many are kept, so that new ones do not repeat them.
    static let capacity = 100

    let folder: URL

    var sentences: [String] {
        (try? read()) ?? []
    }

    /// The one that is shown: the newest, unless it is settled.
    var current: String? {
        sentences.last.flatMap { $0 == settled?.sentence ? nil : $0 }
    }

    var settled: Settled? {
        (try? Data(contentsOf: settledFile))?.kept()
    }

    /// Whether a run is at work on one. It holds the folder until it is done.
    var isBeingWritten: Bool { FolderLock.isHeld(folder) }

    /// How the last run ended, unless there was a suggestion.
    var miss: Miss? {
        (try? Data(contentsOf: missFile))?.kept()
    }

    /// Whether a run has come to something or to nothing between these two moments.
    func hasNews(since start: Date, until now: Date) -> Bool {
        let suggested = FileFacts(of: file.path).map { Date(timeIntervalSince1970: $0.changedAt) }
        return [suggested, miss?.at].compactMap(\.self).contains { start < $0 && $0 <= now }
    }

    func add(_ sentence: String) throws {
        let kept = (try read() + [sentence]).suffix(Self.capacity)
        try Data(kept.map { $0 + "\n" }.joined().utf8).writeWhole(to: file)
        for former in [missFile, settledFile] { try? FileManager.default.removeItem(at: former) }
    }

    /// Makes room for the next one. This one stays in the log, so that it is not suggested again.
    func settle(_ sentence: String, at now: Date) throws {
        try JSONEncoder().encode(Settled(sentence: sentence, at: now)).writeWhole(to: settledFile)
    }

    /// Where there is a suggestion, it stays all the same.
    func recordMiss(_ reason: Miss.Reason, at now: Date) {
        let count = miss.map { $0.reason == reason ? $0.count + 1 : 1 } ?? 1
        try? JSONEncoder().encode(Miss(reason: reason, at: now, count: count)).writeWhole(to: missFile)
    }

    private func read() throws -> [String] {
        guard let data = try Data(contentsIfPresent: file) else { return [] }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            .compactMap { String($0).displayable }
    }

    private var file: URL { folder.appending(path: "suggestions.txt") }
    private var missFile: URL { folder.appending(path: "miss.json") }
    private var settledFile: URL { folder.appending(path: "settled.json") }
}
