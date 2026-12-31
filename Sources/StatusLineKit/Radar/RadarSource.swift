import Foundation

/// The public pages that the lists come from. They are the same for everybody: nothing about the user or their code is
/// sent to any of them.
enum RadarSource: String, CaseIterable {
    case claudeCode
    case platform
    case blog
    case plugins
    case installs
    case models

    var address: String {
        switch self {
        case .claudeCode: "https://api.github.com/repos/anthropics/claude-code/releases?per_page=30"
        case .platform: "https://platform.claude.com/docs/en/release-notes/overview.md"
        case .blog: "https://claude.com/blog/rss.xml"
        case .plugins:
            "https://raw.githubusercontent.com/anthropics/claude-plugins-official/main/.claude-plugin/marketplace.json"
        case .installs:
            "https://raw.githubusercontent.com/anthropics/claude-plugins-official/refs/heads/stats/stats/plugin-installs.json"
        case .models: "https://openrouter.ai/api/v1/models"
        }
    }

    /// What a page says. One that has changed its form reads as nothing, and then the last list stays.
    func items(in page: Data) -> [RadarItem] {
        switch self {
        case .claudeCode: Self.releases(in: page)
        case .platform: Self.platformNotes(in: page)
        case .blog: Self.posts(in: page)
        case .plugins: Self.plugins(in: page)
        case .installs: Self.installs(in: page)
        case .models: Self.models(in: page)
        }
    }

    /// What was added, changed or improved. That something was fixed is nothing to start using.
    private static func releases(in page: Data) -> [RadarItem] {
        (JSONObject.list(parsing: page) ?? []).flatMap { release -> [RadarItem] in
            guard let version = release.text("tag_name"), release.bool("draft") != true,
                let date = release.string("published_at").flatMap({ try? Date($0, strategy: .iso8601) })
            else { return [] }
            let lines = (release.string("body") ?? "").split(whereSeparator: \.isNewline)
            return lines.compactMap { line in
                guard let match = line.wholeMatch(of: /[-*] ((?:Added|Changed|Improved) .+)/),
                    let text = plain(String(match.1))
                else { return nil }
                return RadarItem(
                    kind: .news, source: "Claude Code \(version.drop { $0 == "v" })", text: text,
                    link: release.string("html_url"), date: date)
            }
        }
    }

    /// Markdown with a heading for each day.
    private static func platformNotes(in page: Data) -> [RadarItem] {
        var date: Date?
        return String(decoding: page, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { line in
            if line.hasPrefix("#") {
                let day = line.drop { $0 == "#" || $0 == " " }
                // No hour is given. At noon in Greenwich it is the same day almost everywhere.
                date = Self.date("\(day) 12:00", format: "MMMM d, yyyy HH:mm")
                return nil
            }
            guard let date, let match = line.wholeMatch(of: /[-*] (.+)/), let text = plain(String(match.1)) else {
                return nil
            }
            return RadarItem(
                kind: .news, source: "Claude platform", text: text,
                link: "https://platform.claude.com/docs/en/release-notes/overview", date: date)
        }
    }

    private static func posts(in page: Data) -> [RadarItem] {
        // Whatever a page says, no other file is opened for it.
        let document = try? XMLDocument(data: page, options: .nodeLoadExternalEntitiesNever)
        let posts = (try? document?.nodes(forXPath: "//item")) ?? []
        return posts.compactMap { post in
            let value = { (name: String) in (try? post.nodes(forXPath: name))?.first?.stringValue }
            guard let title = value("title"),
                let date = value("pubDate").flatMap({ Self.date($0, format: "EEE, d MMM yyyy HH:mm:ss zzz") }),
                let text = plain([title, value("description")].compactMap(\.self).joined(separator: ": "))
            else { return nil }
            return RadarItem(kind: .news, source: "Claude blog", text: text, link: value("link"), date: date)
        }
    }

    private static func plugins(in page: Data) -> [RadarItem] {
        (JSONObject(parsing: page)?.objects("plugins") ?? []).compactMap { plugin in
            guard let name = plugin.text("name"), let text = plain("\(name): \(plugin.string("description") ?? "")")
            else { return nil }
            return RadarItem(
                kind: .plugin, source: "Anthropic's plugin marketplace", name: name, text: text,
                link: plugin.string("homepage"))
        }
    }

    /// Only the numbers. The names are given as name@marketplace.
    private static func installs(in page: Data) -> [RadarItem] {
        (JSONObject(parsing: page)?.objects("plugins") ?? []).compactMap { plugin in
            guard let name = plugin.text("plugin")?.split(separator: "@").first,
                let count = plugin.count("unique_installs")
            else { return nil }
            return RadarItem(kind: .plugin, source: "", name: String(name), text: "", installs: count)
        }
    }

    private static func models(in page: Data) -> [RadarItem] {
        (JSONObject(parsing: page)?.objects("data") ?? []).compactMap { model in
            // Variants of a model, such as a free one, have a colon in their names, and aliases a tilde.
            guard let id = model.text("id"), !id.contains(":"), !id.hasPrefix("~"),
                let created = model.number("created")
            else { return nil }
            let prices = ["prompt", "completion"].map { key in
                model.object("pricing")?.string(key).flatMap(Double.init).map { Reading.dollars($0 * 1_000_000) } ?? "?"
            }
            let context = model.count("context_length").map { ", \(Reading.tokens($0)) context" } ?? ""
            let text = """
                \(model.text("name") ?? id) (\(id))\(context), \(prices[0]) in and \(prices[1]) out for a million \
                tokens. \(model.string("description") ?? "")
                """
            return plain(text).map {
                RadarItem(
                    kind: .model, source: "OpenRouter's list of models", name: id, text: $0,
                    link: "https://openrouter.ai/\(id)", date: Date(timeIntervalSince1970: created))
            }
        }
    }

    /// One line of plain text, without the marks of Markdown and HTML.
    private static func plain(_ text: String) -> String? {
        let words = text.replacing(/<[^>]*>/, with: " ").replacing(/\[([^\]]*)\]\([^)]*\)/) { $0.1 }
            .replacing("**", with: "").replacing("`", with: "").split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(400)).displayable
    }

    private static func date(_ text: String, format: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = format
        return formatter.date(from: text)
    }
}
