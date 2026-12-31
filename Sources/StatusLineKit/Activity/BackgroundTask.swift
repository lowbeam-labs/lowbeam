/// Something that goes on in the background and is no agent.
struct BackgroundTask: Codable, Equatable {
    var id: String?
    /// What it is, such as the description of a command.
    var label: String
    /// Whether it is a command. Anything else can go on for as long as it likes, as somebody who watches a file does.
    var isCommand: Bool
}
