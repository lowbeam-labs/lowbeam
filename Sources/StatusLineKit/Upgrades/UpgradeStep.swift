/// What the line about the next upgrade says. Like the one about what to build, it always says something.
enum UpgradeStep: Equatable {
    case find(UpgradeLog.Find)
    /// Somebody is looking.
    case awaited
    /// The session has asked for another project only just now, or it is not clear yet who pays.
    case postponed
    case failed
}
