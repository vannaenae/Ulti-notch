import Foundation

/// How much of a Claude plan is used. Claude Code hands this to its status line command, so it
/// needs no password or token: https://code.claude.com/docs/en/statusline
public struct ClaudeUsage: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        /// 0 to 100.
        public var percent: Double
        public var resetsAt: Date

        public init(percent: Double, resetsAt: Date) {
            self.percent = percent
            self.resetsAt = resetsAt
        }

        /// Several sessions report, and an idle one repeats what it heard last. Usage only grows
        /// until the reset, so the higher number is the newer one.
        func merged(with new: Window) -> Window {
            guard abs(new.resetsAt.timeIntervalSince(resetsAt)) < 300 else { return new.resetsAt > resetsAt ? new : self }
            return new.percent >= percent ? new : self
        }
    }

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

    public func merged(with new: ClaudeUsage) -> ClaudeUsage {
        func pick(_ old: Window?, _ new: Window?) -> Window? { old.flatMap { o in new.map(o.merged) } ?? new ?? old }
        return ClaudeUsage(session: pick(session, new.session), week: pick(week, new.week), updatedAt: new.updatedAt)
    }

    /// Without the ones that have started over since.
    public func current(at now: Date = Date()) -> ClaudeUsage? {
        let live = ClaudeUsage(session: session.flatMap { $0.resetsAt > now ? $0 : nil }, week: week.flatMap { $0.resetsAt > now ? $0 : nil }, updatedAt: updatedAt)
        return live.session == nil && live.week == nil ? nil : live
    }
}
