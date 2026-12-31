// MARK: - How full is the context, and what does its cache save

extension StatusLayout {
    private static let contextLabel = Segment.label("📊", "Context")

    var context: LineLayout {
        LineLayout(
            left: contextSegments, right: cache, details: [.autoCompact, .modelWindow, .growth, .compactions],
            dropOrder: [.contextSize, .bar])
    }

    private var contextSegments: [Segment] {
        // From a compaction to the next answer Claude Code says 0, although what is left is far from nothing.
        if input.contextTokens == 0, input.hasAnswer {
            return [
                Self.contextLabel, Segment([Run(compactions(isJustNow: true), .primary)]),
                Segment(.contextSize, after: ", ", [Run("its size follows with the next answer", .quiet)]),
            ]
        }
        // There is no percentage before the first answer, when nothing is used yet.
        guard let percentage = input.contextPercentage ?? (input.contextTokens == 0 ? 0 : nil) else {
            guard let used = input.contextTokens else { return [] }
            let window = input.modelWindow.map { " of \(Reading.tokens($0))" } ?? ""
            return [
                Self.contextLabel,
                Segment([Run(Reading.tokens(used), .primary), Run("\(window) used", .quiet)]),
            ]
        }
        let end = end(at: percentage)
        // What Claude Code says counts against the whole window, but the session is compacted before that is full.
        let share = input.contextTokens.flatMap { used in
            end.map { $0.isCompaction ? min(100, Double(used) * 100 / Double($0.size)) : percentage }
        }
        let gauge = contextGauge(Reading.percentage(share ?? percentage))
        let compactions = Segment(.compactions, after: ", ", [Run(compactions(isJustNow: false), .quiet)])
        let isCounted = activity?.totals != nil && activity?.isSaved != false && input.contextTokens != 0
        return gauge.segments + room(until: end, after: gauge.detailSeparator) + (isCounted ? [compactions] : [])
    }

    /// How large the context can get, and whether it is compacted then. Nil when nobody can tell, above all at the
    /// beginning, when any size goes with the percentage.
    private func end(at percentage: Double) -> (size: Int, isCompaction: Bool)? {
        guard let used = input.contextTokens, let modelWindow = input.modelWindow else { return nil }
        guard autoCompact.isOn else { return (modelWindow, false) }
        return AutoCompactWindow.size(used: used, percentage: percentage, modelWindow: modelWindow).map { window in
            autoCompact.start(in: window).map { ($0, true) } ?? (window, false)
        }
    }

    private func contextGauge(_ percentage: Int) -> Gauge {
        let (level, verdict): (Level, String?) =
            switch percentage {
            case Gauge.criticalPercentage...: (.critical, "compact now")
            case Self.warningPercentage...: (.warning, "compact soon")
            default: (.good, nil)
            }
        return Gauge(icon: "📊", label: "Context", percentage: percentage, level: level, verdict: verdict)
    }

    /// How much room is left, and how long it lasts.
    private func room(until end: (size: Int, isCompaction: Bool)?, after separator: String) -> [Segment] {
        guard let used = input.contextTokens, let modelWindow = input.modelWindow else { return [] }
        let most = Segment(.modelWindow, after: " ", [Run("(\(Reading.tokens(modelWindow)) max)", .quiet)])
        guard let end else {
            let words =
                used == 0
                ? [Run("nothing used yet", .quiet)] : [Run(Reading.tokens(used), .primary), Run(" used", .quiet)]
            return [Segment(.contextSize, after: separator, words), most]
        }
        let left = max(0, end.size - used)
        var segments = [
            Segment(
                .contextSize, after: separator,
                [Run(Reading.tokens(left), .primary), Run(" of \(Reading.tokens(end.size)) left", .quiet)])
        ]
        if end.isCompaction { segments.append(Segment(.autoCompact, after: " ", [Run("until auto-compact", .quiet)])) }
        if end.size != modelWindow { segments.append(most) }
        // Less than half a thousand in a minute would read as nothing.
        if let growth = activity?.contextGrowth, growth * 60 >= 500, left > 0 {
            let pace = "+\(Reading.tokens(Int(clamping: growth * 60)))/min"
            let time = "full in \(Reading.duration(seconds: Double(left) / growth))"
            segments.append(Segment(.growth, after: ", ", [Run("\(pace), \(time)", .quiet)]))
        }
        return segments
    }

    private func compactions(isJustNow: Bool) -> String {
        switch activity?.totals?.compactions ?? (isJustNow ? 1 : 0) {
        case 0: isJustNow ? "compacted" : "not compacted yet"
        case 1: isJustNow ? "compacted" : "compacted once"
        case let count: isJustNow ? "compacted for the \(Reading.ordinal(count)) time" : "compacted \(count) times"
        }
    }

    private var cache: [Segment] {
        if input.isCacheCold {
            return [
                Segment([.icon("🧊"), Run("cache cold", .primary)]),
                Segment(after: ", ", [Run("the next message costs more", .quiet)]),
            ]
        }
        guard let cache = input.cache else { return [] }
        let share = Reading.percentage(cache.hitRatio * 100)
        var segments = [Segment([.icon("💾"), Run("\(share)%", .primary), Run(" cache hits", .quiet)])]
        let price = input.modelID.flatMap { ModelPrice.find($0, tokens: input.contextTokens ?? 0, in: prices) }
        if let savings = price.flatMap({ cache.savings(at: $0) }), savings >= 0.01 {
            segments.append(Segment(after: ", ", [Run(Reading.dollars(savings), .primary), Run(" saved", .quiet)]))
        }
        if let start = activity?.cacheCountedSince { segments.append(Segment([Run(" " + since(start), .quiet)])) }
        if let read = cache.read {
            let tokens = "\(Reading.tokens(read)) read, \(Reading.tokens(cache.written)) written"
            segments.append(Segment(after: ", ", [Run(tokens, .quiet)]))
        }
        return segments
    }
}
