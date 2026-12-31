import Foundation

/// The fields of Claude Code's JSON that the status line shows, all of them documented at
/// https://code.claude.com/docs/en/statusline#available-data
struct StatusInput {
    struct Repository {
        var name: String
        var link: Link?
    }

    struct PullRequest {
        enum Review: String {
            case approved, pending, draft
            case changesRequested = "changes_requested"
        }

        var number: Int
        var isMergeRequest: Bool
        var review: Review?
        var link: Link?
    }

    struct Limit: Codable, Equatable {
        enum Period: String, Codable {
            case daily, weekly, monthly
        }

        var percentage: Double
        /// Seconds since 1970.
        var resetsAt: Double?
        /// How long it is, and how many US dollars it comes to. Only a spend limit says so, and not at once.
        var period: Period?
        var dollars: Double?
    }

    var session: String?
    /// The name it was given, or a title that Claude Code made from its beginning.
    var sessionName: String?
    /// The path of the file with the conversation.
    var transcript: String?
    /// The path as it is on disk, where git runs; what is shown of it is cleaned first.
    var directory: String
    /// Where the session was started.
    var start: String?
    var repository: Repository?
    var worktree: String?
    var pullRequest: PullRequest?
    var agent: String?
    var model: String?
    /// The way programs call the model, such as claude-opus-5-6.
    var modelID: String?
    var effort: String?

    var contextPercentage: Double?
    /// 0 before the first answer, and again from a compaction to the next answer.
    var contextTokens: Int?
    /// How many tokens the model can hold.
    var modelWindow: Int?
    /// Whether the conversation has had an answer.
    var hasAnswer: Bool
    /// Whether one has come since Claude Code was started or has taken the session up again. Its limits come with that.
    var hasNewAnswer: Bool
    /// How long the session has waited for answers, in milliseconds.
    var answerTime: Double
    /// Those that the last answer has told of.
    var limits: [LimitKind: Limit]
    var isCacheCold: Bool
    /// Nil before the first answer, and when nobody says that there is a cache.
    var cache: CacheUse?
    /// Estimated by Claude Code at list prices, in US dollars.
    var cost: Double?
    /// How long the session has been running, in seconds.
    var duration: Double?
    /// How many lines of code Claude has written and taken away.
    var lines: LineCount?

    /// `workingDirectory` is where we are when it does not say so. Nil when the data is not a JSON object.
    init?(json: Data, workingDirectory: String = "") {
        guard let root = JSONObject(parsing: json) else { return nil }
        let workspace = root.object("workspace")
        let context = root.object("context_window")
        let limits = root.object("rate_limits")
        let cache = root.object("prompt_cache")
        let totals = root.object("cost")

        session = root.string("session_id")
        sessionName = root.text("session_name")
        transcript = root.string("transcript_path")
        directory = workspace?.string("current_dir") ?? root.string("cwd") ?? workingDirectory
        start = workspace?.string("project_dir")
        repository = workspace?.object("repo").flatMap(Repository.init)
        worktree = root.object("worktree")?.text("name") ?? workspace?.text("git_worktree")
        pullRequest = root.object("pr").flatMap(PullRequest.init)
        agent = root.object("agent")?.text("name")
        model = root.object("model")?.text("display_name")
        modelID = root.object("model")?.string("id")
        effort = root.object("effort")?.text("level")

        contextPercentage = context?.number("used_percentage")
        contextTokens = context?.count("total_input_tokens")
        modelWindow = context?.count("context_window_size")
        // The statistics of its cache begin with the first answer, and stay when the context is compacted.
        hasNewAnswer = cache != nil
        hasAnswer = hasNewAnswer || (contextTokens ?? 0) > 0
        answerTime = totals?.number("total_api_duration_ms") ?? 0
        self.limits = LimitKind.allCases.reduce(into: [:]) { all, kind in
            all[kind] = limits?.object(kind.rawValue).flatMap(Limit.init)
        }
        if cache?.bool("caching_observed") == true, let ratio = cache?.number("hit_ratio") {
            self.cache = CacheUse(
                hitRatio: min(1, ratio), written: cache?.count("cache_write_tokens") ?? 0,
                isLongLived: cache?.string("ttl") == "1h")
        }
        isCacheCold = cache?.bool("caching_observed") == true && cache?.bool("warm") == false
        cost = totals?.number("total_cost_usd")
        duration = totals?.number("total_duration_ms").map { $0 / 1000 }
        if let added = totals?.count("total_lines_added"), let removed = totals?.count("total_lines_removed") {
            lines = LineCount(added: added, removed: removed)
        }
    }
}

extension StatusInput.Repository {
    fileprivate init?(_ object: JSONObject) {
        guard let name = object.text("name") else { return nil }
        self.name = name
        if let host = object.string("host"), let owner = object.string("owner") {
            link = Link(host: host, path: "/\(owner)/\(name)")
        }
    }
}

extension StatusInput.PullRequest {
    fileprivate init?(_ object: JSONObject) {
        guard let number = object.count("number") else { return nil }
        self.number = number
        isMergeRequest = object.string("kind") == "mr"
        review = object.string("review_state").flatMap(Review.init)
        link = object.string("url").flatMap(Link.init)
    }
}

extension StatusInput.Limit {
    fileprivate init?(_ object: JSONObject) {
        guard let percentage = object.number("used_percentage") else { return nil }
        self.percentage = percentage
        resetsAt = object.number("resets_at")
        period = object.string("period").flatMap(Period.init)
        dollars = object.number("limit_usd")
    }
}
