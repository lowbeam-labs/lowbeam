import Foundation

/// How git is asked what has changed. On the way it must not start a program that somebody else has chosen: the
/// settings of a repository can name some, and they can come from a stranger, in a folder that was downloaded.
enum GitCommands {
    /// Runs commands in a directory, all of them at the same time, and within this time.
    typealias Run = (_ commands: [Command], _ directory: String, _ timeout: Duration) -> [CommandResult]

    /// Without optional locks, git never writes to the index, so it cannot get in the way of a commit made meanwhile. A
    /// folder in a repository can look like a repository itself, with settings that were cloned along with everything
    /// else: it does not count as one.
    private static let git = ["git", "--no-optional-locks", "-c", "safe.bareRepository=explicit"]
    /// Has git name every setting that it goes by in a directory, each of them after the place that it comes from. No
    /// program is started for that, and nobody but git itself can say for certain where it looks.
    private static let settings = Command(git + ["config", "--list", "--null", "--show-scope", "--name-only"])
    /// Where settings are that no repository brings along.
    private static let ownPlaces: Set = ["system", "global", "command"]

    /// What git says about a directory: where the branch and the files are, and how many lines of theirs are not
    /// committed, staged or not. A file that has only moved has none. Git is not asked where it could start a program
    /// of somebody whom nobody trusts, for a session that was started in `start`.
    static func changes(
        in directory: String, startedIn start: String?, within timeout: Duration,
        _ run: Run = Command.run(_:in:timeout:)
    ) -> [CommandResult] {
        let deadline = ContinuousClock.now + timeout
        guard let tree = WorkingTree(around: directory) else { return [.notStarted, .notStarted] }
        // Claude Code has asked whether the user trusts the folder that it was started in, and calls git there itself.
        // Nobody was asked about any other.
        let isOwn = start.flatMap(WorkingTree.init)?.mainFolder.path == tree.mainFolder.path
        if !isOwn {
            switch run([settings], directory, timeout)[0] {
            case .finished(succeeded: true, let names) where !namesProgram(names): break
            case .timedOut: return [.timedOut, .timedOut]
            case .finished, .notStarted: return [.notStarted, .notStarted]
            }
        }
        let git = git + (isOwn ? [] : ["-c", "core.fsmonitor=false"])
        // In each submodule, git goes by the settings of that.
        let options = isOwn ? [] : ["--ignore-submodules=dirty"]
        return run(
            [
                Command(git + ["status", "--porcelain=v2", "--branch"] + options),
                Command(git + ["diff-index", "--numstat", "--find-renames"] + options + ["HEAD", "--"]),
            ], directory, deadline - .now)
    }

    /// Whether the repository itself has a setting that has these commands start a program: a filter, one that Git LFS
    /// is to call, or a hook. Git also gets what is missing in a repository with a program, when a setting says from
    /// where.
    private static func namesProgram(_ settings: [UInt8]) -> Bool {
        let words = settings.split(separator: 0).map { String(decoding: $0, as: UTF8.self).lowercased() }
        return stride(from: 0, to: words.count - 1, by: 2).contains { index in
            let (place, name) = (words[index], words[index + 1])
            return !ownPlaces.contains(place)
                && (["filter.", "lfs.extension.", "hook."].contains(where: name.hasPrefix)
                    || ["promisor", "partialclone", "partialclonefilter"].contains { name.hasSuffix(".\($0)") })
        }
    }
}
