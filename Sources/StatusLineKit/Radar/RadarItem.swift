import Foundation

/// One thing that there is in the world of AI: an entry of some release notes, a plugin or a model.
struct RadarItem: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case news
        case plugin
        case model
    }

    var kind: Kind
    /// Where it comes from, such as "Claude Code 2.1.354".
    var source: String
    /// What a plugin or a model is called. By that it stays the same thing when its text changes.
    var name: String?
    var text: String
    var link: String?
    /// When it came out, as far as that is known.
    var date: Date?
    /// How many people have installed it.
    var installs: Int?

    /// Short, and always the same for the same thing, so that one can point at it while the lists change.
    var id: String {
        String(StableHash.hexadecimal("\(kind.rawValue)\n\(name ?? text)").suffix(8))
    }
}
