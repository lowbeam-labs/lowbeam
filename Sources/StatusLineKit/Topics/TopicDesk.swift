import Foundation

/// What a session is about.
struct Subject: Codable, Equatable {
    var topic: String
    /// What all of the work in it comes to, when Claude has said so in numbers.
    var goal: Goal?
}

/// Knows what each session is about, and has it looked up again when its conversation has gone on.
struct TopicDesk {
    private struct Entry: Codable {
        var subject: Subject?
        var askedAt: Date
        /// How long the file of the conversation was then.
        var size: UInt64
    }

    /// A subject lasts for more than a few messages.
    static let pause: TimeInterval = 600

    var cache: Cache
    var ask: (_ reference: SessionReference) -> Void
    /// Whether it is clear yet who pays for it.
    var isPayerKnown = true

    /// Nil until it is known.
    func subject(of reference: SessionReference, now: Date) -> Subject? {
        guard let session = reference.session else { return nil }
        let entry: Entry? = cache.value(for: key(of: session))
        if isPayerKnown, let transcript = reference.transcript, let size = FileFacts(of: transcript)?.size,
            size != entry?.size, entry.map({ now.isOver(Self.pause, since: $0.askedAt) }) ?? true
        {
            let asked = Entry(subject: entry?.subject, askedAt: now, size: size)
            cache.store(asked, for: key(of: session)) { ask(reference) }
        }
        return entry?.subject
    }

    func set(_ subject: Subject, of session: String, now: Date) {
        let entry: Entry? = cache.value(for: key(of: session))
        let new = Entry(subject: subject, askedAt: entry?.askedAt ?? now, size: entry?.size ?? 0)
        cache.store(new, for: key(of: session))
    }

    private func key(of session: String) -> String { "subject\n\(session)" }
}
