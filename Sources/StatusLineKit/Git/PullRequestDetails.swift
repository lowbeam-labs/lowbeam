import Foundation

/// What GitHub says about a pull request and Claude Code does not.
struct PullRequestDetails: Codable, Equatable {
    /// How many of its checks stand how.
    struct Checks: Codable, Equatable {
        var passed = 0
        var failed = 0
        var pending = 0

        var total: Int { passed + failed + pending }
    }

    /// Nil when nobody can say, for example because nobody is signed in.
    var checks: Checks?
    var lines: LineCount?
    /// Whether it cannot be merged, because the same places were changed on both sides. Nil as long as GitHub looks at
    /// that.
    var hasConflicts: Bool?
    /// The full name of its last commit, which the checks are about.
    var commit: String?

    /// With what was known before where this says nothing. What was said about the checks of another commit does not
    /// count.
    func completed(with former: PullRequestDetails?) -> PullRequestDetails {
        PullRequestDetails(
            checks: checks ?? (commit == former?.commit ? former?.checks : nil), lines: lines ?? former?.lines,
            hasConflicts: hasConflicts ?? former?.hasConflicts, commit: commit ?? former?.commit)
    }
}

/// As GitHub's own program says it: https://cli.github.com/manual/gh_pr_checks and
/// https://cli.github.com/manual/gh_pr_view
extension PullRequestDetails {
    static func checksCommand(_ address: String) -> Command {
        Command(["gh", "pr", "checks", address, "--json", "bucket"])
    }

    static func viewCommand(_ address: String) -> Command {
        Command(["gh", "pr", "view", address, "--json", "additions,deletions,mergeable,headRefOid"])
    }

    /// From what the two commands print. Either can be something else than JSON.
    init(checks: Data, view: Data) {
        self.checks = Checks(json: checks)
        guard let view = JSONObject(parsing: view) else { return }
        if let added = view.count("additions"), let removed = view.count("deletions") {
            lines = LineCount(added: added, removed: removed)
        }
        hasConflicts = ["CONFLICTING": true, "MERGEABLE": false][view.string("mergeable") ?? ""]
        commit = view.string("headRefOid")
    }
}

extension PullRequestDetails.Checks {
    /// Nil when it is no list of checks.
    fileprivate init?(json: Data) {
        guard let checks = JSONObject.list(parsing: json) else { return nil }
        for check in checks {
            switch check.string("bucket") {
            case "pass": passed += 1
            case "fail", "cancel": failed += 1
            case "pending": pending += 1
            // One that is skipped says nothing.
            default: break
            }
        }
    }
}
