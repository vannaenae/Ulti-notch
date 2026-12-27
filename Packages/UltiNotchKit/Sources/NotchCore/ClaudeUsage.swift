import Foundation

/// How much of a Claude plan is used. Claude Code says so when asked, and also hands it to its
/// status line command, so this needs no password or token: https://code.claude.com/docs/en/statusline
/// Codex's limits have the same shape and use it too.
public struct ClaudeUsage: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        /// 0 to 100.
        public var percent: Double
        /// Nil when nothing has been used since the last reset.
        public var resetsAt: Date?
        /// Its length in words. Nil for Claude, whose windows are always 5 hours and a week.
        public var name: String?

        public init(percent: Double, resetsAt: Date?, name: String? = nil) {
            self.percent = percent
            self.resetsAt = resetsAt
            self.name = name
        }

        /// Several sessions report, and an idle one repeats what it heard last. Usage only grows
        /// until the reset, so the higher number is the newer one.
        func merged(with new: Window) -> Window {
            guard let reset = new.resetsAt, let resetsAt else { return new }
            guard ClaudeUsage.isSameReset(reset, resetsAt) else { return reset > resetsAt ? new : self }
            return new.percent >= percent ? new : self
        }
    }

    /// The same reset is given a few minutes apart from one report to the next.
    static let resetWobble: TimeInterval = 300
    static func isSameReset(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < resetWobble }

    public var session: Window?
    public var week: Window?
    public var updatedAt: Date

    public init(session: Window?, week: Window?, updatedAt: Date) {
        self.session = session
        self.week = week
        self.updatedAt = updatedAt
    }

    /// Nil when there is nothing to show: no paid plan, or no answer from Claude yet.
    public init?(statusLine json: Data, now: Date = Date()) {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any] else { return nil }
        func window(_ name: String) -> Window? {
            guard let limit = limits[name] as? [String: Any], let used = limit["used_percentage"] as? Double,
                  let reset = limit["resets_at"] as? Double else { return nil }
            return Window(percent: min(max(used, 0), 100), resetsAt: Date(timeIntervalSince1970: reset))
        }
        self.init(session: window("five_hour"), week: window("seven_day"), updatedAt: now)
        if session == nil, week == nil { return nil }
    }

    /// Codex's `rate_limits`. A window that doesn't say how long it is or when it starts over is
    /// left out: https://github.com/openai/codex, codex-rs/protocol/src/protocol.rs
    init?(codex limits: [String: Any], at date: Date) {
        func window(_ key: String) -> Window? {
            guard let limit = limits[key] as? [String: Any], let used = limit["used_percent"] as? Double,
                  let minutes = limit["window_minutes"] as? Int, minutes > 0, let reset = limit["resets_at"] as? Double else { return nil }
            return Window(percent: min(max(used, 0), 100), resetsAt: Date(timeIntervalSince1970: reset), name: Self.name(minutes: minutes))
        }
        self.init(session: window("primary"), week: window("secondary"), updatedAt: date)
        if session == nil, week == nil { return nil }
    }

    static func name(minutes: Int) -> String {
        // Codex can be a minute off, like 299 for 5 hours.
        let hours = Int((Double(minutes) / 60).rounded())
        guard hours > 0, abs(minutes - hours * 60) <= 3 else { return "\(minutes) minutes" }
        if hours == 7 * 24 { return "Week" }
        if hours % 24 == 0 { return hours == 24 ? "1 day" : "\(hours / 24) days" }
        return hours == 1 ? "1 hour" : "\(hours) hours"
    }

    public func merged(with new: ClaudeUsage) -> ClaudeUsage {
        func pick(_ old: Window?, _ new: Window?) -> Window? { old.flatMap { o in new.map(o.merged) } ?? new ?? old }
        return ClaudeUsage(session: pick(session, new.session), week: pick(week, new.week), updatedAt: new.updatedAt)
    }

    /// Without the ones that have started over since.
    public func current(at now: Date = Date()) -> ClaudeUsage? {
        func live(_ window: Window?) -> Window? { window.flatMap { $0.resetsAt ?? .distantFuture > now ? $0 : nil } }
        let live = ClaudeUsage(session: live(session), week: live(week), updatedAt: updatedAt)
        return live.session == nil && live.week == nil ? nil : live
    }
}

/// Claude Code's answer when asked about the plan.
public enum ClaudePlan: Equatable, Sendable {
    case limits(ClaudeUsage)
    /// Signed out, or signed in with something that has no plan, like an API key.
    case noLimits
    /// Too old to know, no connection, or an answer we don't understand.
    case noAnswer
    /// No Claude Code on this Mac.
    case noProgram

    /// None of the user's hooks, tools or settings run for this, and no conversation is saved.
    public static let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--safe-mode",
                                   "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence"]
    /// The Agent SDK's request for usage. Marked experimental there, so it may change.
    public static let question = #"{"type":"control_request","request_id":"ulti-notch","request":{"subtype":"get_usage","skip_behaviors":true}}"# + "\n"

    public init(reply: Data?, now: Date = Date()) {
        self = .noAnswer
        for line in (reply ?? Data()).split(separator: 0x0A) {
            guard let json = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], json["type"] as? String == "control_response",
                  let answer = (json["response"] as? [String: Any])?["response"] as? [String: Any] else { continue }
            if answer["rate_limits_available"] as? Bool == false {
                self = .noLimits
                return
            }
            let limits = answer["rate_limits"] as? [String: Any]
            func window(_ name: String) -> ClaudeUsage.Window? {
                guard let limit = limits?[name] as? [String: Any], let used = limit["utilization"] as? Double else { return nil }
                let reset = (limit["resets_at"] as? String).flatMap { time in
                    (try? Date(time, strategy: .iso8601)) ?? (try? Date(time, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
                }
                return .init(percent: min(max(used, 0), 100), resetsAt: reset)
            }
            let usage = ClaudeUsage(session: window("five_hour"), week: window("seven_day"), updatedAt: now)
            if usage.session != nil || usage.week != nil { self = .limits(usage) }
            return
        }
    }
}
