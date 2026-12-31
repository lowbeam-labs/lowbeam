import Foundation

/// Finds out what a session is about, by asking Claude Code about the end of its conversation.
package struct TopicFinder {
    static let timeout: Duration = .seconds(120)
    /// More would push everything else out of the line.
    static let columns = 44

    var model: String
    var run: (_ run: BackgroundRun, _ input: String) -> CommandResult
    var recordCost: (Double) -> Void
    var desk: TopicDesk

    package func find(_ reference: SessionReference, now: Date = Date()) {
        guard let session = reference.session, let transcript = reference.transcript else { return }
        let conversation = Conversation(endOf: URL(filePath: transcript))
        guard !conversation.messages.isEmpty,
            case .finished(_, let output) = run(
                TopicRequest.run(model: model), TopicRequest.prompt(for: conversation)),
            let answer = BackgroundAnswer(json: Data(output))
        else { return }
        if let cost = answer.cost { recordCost(cost) }
        guard let texts = answer.texts, let topic = texts.text("topic") else { return }
        let line = topic.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let goal = texts.text("progress").flatMap {
            Goal(quote: $0, unit: texts.text("counted") ?? "", messages: conversation.messages)
        }
        desk.set(Subject(topic: line.abridged(to: Self.columns), goal: goal), of: session, now: now)
    }
}
