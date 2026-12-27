import Foundation

/// A plan that's nearly used, or used up.
public struct LimitWarning: Equatable, Sendable {
    public let tool: AgentTool
    /// The window's length: "5 hours", "Week".
    public let window: String
    public let percent: Double
    public let resetsAt: Date

    public init(tool: AgentTool, window: String, percent: Double, resetsAt: Date) {
        self.tool = tool
        self.window = window
        self.percent = percent
        self.resetsAt = resetsAt
    }

    public var isUsedUp: Bool { percent >= 100 }
    /// 99.6 isn't the limit yet, so it doesn't say 100.
    public var shownPercent: Int { isUsedUp ? 100 : min(99, Int(percent.rounded())) }

    /// One short line, or the notch cuts off the time. With the day when it isn't today.
    public func text(now: Date = Date()) -> String {
        let time = resetsAt.formatted(date: .omitted, time: .shortened)
        let reset = Calendar.current.isDate(resetsAt, inSameDayAs: now) ? time : "\(resetsAt.formatted(.dateTime.weekday(.abbreviated))) \(time)"
        let plan = tool == .claude ? "Claude" : "Codex"
        if isUsedUp { return "\(plan): \(limitName) limit hit, resets \(reset)" }
        let used = window == "Week" ? "this week" : "of \(window) used"
        return "\(plan): \(shownPercent)% \(used), resets \(reset)"
    }

    /// "5 hours" becomes "5-hour".
    private var limitName: String {
        if window == "Week" { return "weekly" }
        return (window.hasSuffix("s") ? String(window.dropLast()) : window).replacingOccurrences(of: " ", with: "-")
    }
}

/// Which warnings were given, so each comes once per reset. Saved between launches.
public struct LimitWarnings: Codable, Equatable, Sendable {
    struct Said: Codable, Equatable, Sendable {
        var tool: AgentTool
        var window: String
        var resetsAt: Date
        var level: Int
    }

    private(set) var said: [Said] = []

    public init() {}

    /// What to say now, if anything. Of several, the most used one: the others count as said.
    /// `level` is the percentage to warn from, 0 for never.
    public mutating func check(_ plans: [AgentTool: ClaudeUsage], level: Int, now: Date = Date()) -> LimitWarning? {
        // Kept a little past the reset: its time wobbles, and a late report would be news again.
        said.removeAll { now.timeIntervalSince($0.resetsAt) > ClaudeUsage.resetWobble }
        guard level > 0 else { return nil }
        var new: [LimitWarning] = []
        for (tool, usage) in plans {
            // Old numbers from before a reset say nothing about now.
            guard let usage = usage.current(at: now) else { continue }
            for (window, usual) in [(usage.session, "5 hours"), (usage.week, "Week")] {
                guard let window, let reset = window.resetsAt else { continue }
                let reached = window.percent >= 100 ? 100 : window.percent >= Double(level) ? level : 0
                let length = window.name ?? usual
                let known = said.firstIndex { $0.tool == tool && $0.window == length && ClaudeUsage.isSameReset($0.resetsAt, reset) }
                guard reached > (known.map { said[$0].level } ?? 0) else { continue }
                if let known {
                    said[known].level = reached
                } else {
                    said.append(Said(tool: tool, window: length, resetsAt: reset, level: reached))
                }
                new.append(LimitWarning(tool: tool, window: length, percent: window.percent, resetsAt: reset))
            }
        }
        // Both used up: the one that takes longer is the one to know about.
        return new.max { ($0.percent, $0.resetsAt) < ($1.percent, $1.resetsAt) }
    }
}
