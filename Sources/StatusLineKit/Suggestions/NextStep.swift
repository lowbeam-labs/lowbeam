/// What the line about the next thing to build says. It always says something, because a line that is missing looks
/// like one that is broken.
enum NextStep: Equatable {
    case suggestion(String)
    /// The first one is being written.
    case awaited
    /// Nobody has said yet what is going to be built, and there is no code that would tell.
    case open
    /// The session has asked for the first suggestion for something else only just now, or it is not clear yet who
    /// pays.
    case postponed
    case failed
}
