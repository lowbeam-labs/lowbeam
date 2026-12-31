import Foundation
import Testing

@testable import StatusLineKit

struct RadarTests {
    /// Stands in for the network: has pages by their source, and remembers what was asked for.
    private final class FakeNetwork {
        var pages: [RadarSource: Download.Answer] = [:]
        private(set) var requests: [(source: RadarSource, mark: String?)] = []

        func get(_ address: String, _ mark: String?) -> Download.Answer? {
            guard let source = RadarSource.allCases.first(where: { $0.address == address }) else { return nil }
            requests.append((source, mark))
            return pages[source]
        }
    }

    private let network = FakeNetwork()
    private let temporary: TemporaryFolder
    private let radar: Radar
    private let start: Date

    init() throws {
        temporary = try TemporaryFolder()
        radar = Radar(folder: temporary.url.appending(path: "radar"), download: network.get)
        start = try Date("2026-12-21T20:00:00Z", strategy: .iso8601)
        network.pages = [
            .platform: page("### December 21, 2026\n* News of today\n### November 1, 2026\n* Old news"),
            .blog: page(
                "<rss><item><title>A post</title><pubDate>Thu, 17 Dec 2026 01:00:00 GMT</pubDate></item></rss>"),
            .plugins: page(#"{"plugins": [{"name": "rare"}, {"name": "popular"}, {"name": "uncounted"}]}"#),
            .installs: page(
                #"{"plugins": [{"plugin": "rare@x", "unique_installs": 7}, {"plugin": "popular@x", "unique_installs": 9000}]}"#
            ),
        ]
    }

    private func page(_ text: String, mark: String? = "m1") -> Download.Answer { .page(Data(text.utf8), mark: mark) }

    private func items(hour: Double = 0) throws -> [RadarItem] { try radar.items(now: start + hour * 3600) }

    private func list(_ kind: RadarItem.Kind) throws -> [String] {
        let file = radar.lists.appending(path: Radar.name(of: kind))
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    @Test("News of the last 30 days, the newest first, then plugins by their installs")
    func order() throws {
        #expect(
            try items().map { $0.name ?? $0.text } == ["News of today", "A post", "popular", "rare", "uncounted"])
        #expect(try items().map(\.installs) == [nil, nil, 9000, 7, nil])
        #expect(try items(hour: 24 * 28).map { $0.name ?? $0.text }.first == "News of today")
        #expect(try !items(hour: 24 * 31).contains { $0.kind == .news })
    }

    @Test("The lists are text files, with an ID, the day or the installs, and the source on each line")
    func lists() throws {
        let items = try items()
        #expect(try list(.news).first == "\(items[0].id) | 2026-12-21 | Claude platform | News of today")
        #expect(
            try list(.plugin).first == "\(items[2].id) | 9,000 installs | Anthropic's plugin marketplace | popular:")
        #expect(try list(.model).isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: radar.lists.path)
        #expect(Set(names) == ["news.txt", "plugins.txt", "models.txt"])
    }

    @Test("A list is good for three hours; then the server is asked whether there is another version")
    func freshness() throws {
        _ = try items()
        let count = network.requests.count
        _ = try items(hour: 2.9)
        // The two pages that could not be had the first time are tried again, and no other.
        #expect(network.requests.dropFirst(count).map(\.source) == [.claudeCode, .models])

        network.pages[.platform] = .unchanged
        _ = try items(hour: 3)
        #expect(network.requests.last { $0.source == .platform }?.mark == "m1")
        #expect(try items(hour: 3).first?.text == "News of today")
        let later = network.requests.count
        _ = try items(hour: 5.9)
        #expect(!network.requests.dropFirst(later).contains { $0.source == .platform })
    }

    @Test("A page that cannot be had, or that has changed its form, keeps its last list")
    func failures() throws {
        let first = try items()
        network.pages = [.platform: page("<html>Moved</html>"), .plugins: page("{}")]
        #expect(try items(hour: 4) == first)
    }

    @Test("A plugin is new when it was not in the list before. Of the first list nobody knows")
    func newPlugins() throws {
        #expect(try items().allSatisfy { $0.kind != .plugin || $0.date == nil })
        network.pages[.plugins] = page(#"{"plugins": [{"name": "popular"}, {"name": "brand-new"}]}"#)
        let later = try items(hour: 5).filter { $0.kind == .plugin }
        #expect(later.map(\.name) == ["brand-new", "popular"])
        #expect(later.map(\.date) == [start + 5 * 3600, nil])
        #expect(try items(hour: 24 * 15).filter { $0.kind == .plugin }.map(\.name) == ["popular", "brand-new"])
        #expect(try items(hour: 24 * 15).allSatisfy { $0.kind != .plugin || $0.date == nil })
    }

    @Test("Without the network there is nothing the first time")
    func offline() throws {
        network.pages = [:]
        #expect(try items().isEmpty)
    }

    @Test("A thing keeps its ID when its text changes or others come and go, and different things have different ones")
    func ids() {
        let plugin = RadarItem(kind: .plugin, source: "a", name: "swift-lsp", text: "one")
        #expect(plugin.id == RadarItem(kind: .plugin, source: "b", name: "swift-lsp", text: "two").id)
        #expect(plugin.id != RadarItem(kind: .model, source: "a", name: "swift-lsp", text: "one").id)
        let news = (0..<2000).map { RadarItem(kind: .news, source: "a", text: "news \($0)").id }
        #expect(Set(news).count == 2000)
        #expect(news.allSatisfy { $0.count <= 8 && $0.allSatisfy(\.isHexDigit) })
    }

    @Test("A damaged file is replaced")
    func damage() throws {
        let first = try items()
        try Data("{".utf8).write(to: radar.folder.appending(path: "radar.json"))
        #expect(try items(hour: 1) == first)
    }
}
