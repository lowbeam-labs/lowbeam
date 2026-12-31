/// The session that something is done for in the background. Whoever does it by hand has none.
package struct SessionReference: Equatable {
    var session: String?
    /// The file with its conversation.
    var transcript: String?
    /// The directory it was started in.
    var start: String?
}

extension SessionReference {
    /// How this program is told about it when it is started again.
    var arguments: [String] { [session, transcript, start].map { $0 ?? "" } }

    package init(arguments: some Collection<String>) {
        let values = arguments.prefix(3).map { $0.isEmpty ? nil : $0 } + [nil, nil, nil]
        self.init(session: values[0], transcript: values[1], start: values[2])
    }

    package var isEmpty: Bool { session == nil }
}

extension StatusInput {
    var reference: SessionReference { SessionReference(session: session, transcript: transcript, start: start) }
}
