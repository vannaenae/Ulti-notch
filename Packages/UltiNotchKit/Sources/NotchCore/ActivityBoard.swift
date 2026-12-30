import Foundation

/// What the island should show right now.
public struct ActivityResolution: Hashable, Sendable {
    public var primary: LiveActivity?
    /// Earliest moment the resolution can change on its own (a transient expiring).
    /// The host schedules exactly one timer for it, so nothing polls while idle.
    public var nextChange: Date?

    public init(primary: LiveActivity? = nil, nextChange: Date? = nil) {
        self.primary = primary
        self.nextChange = nextChange
    }

    public static let empty = ActivityResolution()
}

/// What was announced last, so a meeting isn't announced again each time the volume or the
/// headphones took its place for a moment.
public struct Announcements: Sendable {
    private var ongoing: LiveActivity?
    private var brief: LiveActivity?

    public init() {}

    /// Call with everything shown, also what doesn't ask to be announced.
    public mutating func isNew(_ activity: LiveActivity) -> Bool {
        let last = activity.isTransient ? brief : ongoing
        if activity.isTransient { brief = activity } else { ongoing = activity }
        // Withdrawn and published again, the same words are news: a tool asking the same thing twice.
        return activity.id != last?.id || activity.startedAt != last?.startedAt || activity.content.headline != last?.content.headline
    }
}

/// Holds every live activity from every module and decides which one wins.
///
/// A value type with no clock and no timers: callers pass `now`. That keeps the
/// arbitration rules deterministic and fully unit-testable.
public struct ActivityBoard: Hashable, Sendable {
    public private(set) var activities: [LiveActivity.ID: LiveActivity] = [:]
    /// Time stands still for news, while a prompter has the notch.
    private var heldSince: Date?

    public init() {}

    public mutating func hold(now: Date) { heldSince = heldSince ?? now }

    /// What asked to be noticed meanwhile gets its turn now, one after the other. A volume bar is old news.
    public mutating func release(now: Date) {
        guard heldSince != nil else { return }
        let waited = activities.values.filter { $0.isTransient && $0.requestsPeek }.sorted(by: Self.ranks)
        heldSince = nil
        var start = now
        for var activity in waited.prefix(3) {
            guard case .transient(let seconds) = activity.lifetime else { continue }
            activity.updatedAt = start
            activities[activity.id] = activity
            start += seconds
        }
        pruneExpired(now: now)
    }

    /// Only news waits. A volume bar or a session at work ends when it would have.
    private func isWaiting(_ activity: LiveActivity) -> Bool { heldSince != nil && activity.requestsPeek }
    private func isExpired(_ activity: LiveActivity, at now: Date) -> Bool { !isWaiting(activity) && activity.isExpired(at: now) }

    /// Inserts or updates an activity. `startedAt` survives updates, so a playing
    /// track keeps its recency when only the scrub position changes.
    public mutating func upsert(_ activity: LiveActivity, now: Date) {
        var next = activity
        if let existing = activities[activity.id] {
            next.startedAt = existing.startedAt
        } else {
            next.startedAt = now
        }
        // Only expiry needs it. For the rest a new time would look like a change and redraw the island.
        next.updatedAt = next.isTransient ? now : next.startedAt
        activities[activity.id] = next
    }

    @discardableResult
    public mutating func withdraw(_ id: LiveActivity.ID) -> LiveActivity? {
        activities.removeValue(forKey: id)
    }

    /// Removes everything a module published. Called when a module is switched off.
    public mutating func withdrawAll(from module: ModuleID) {
        activities = activities.filter { $0.key.module != module }
    }

    public mutating func pruneExpired(now: Date) {
        activities = activities.filter { !isExpired($0.value, at: now) }
    }

    public func resolve(now: Date) -> ActivityResolution {
        let live = activities.values.filter { !isExpired($0, at: now) }
        guard let primary = live.min(by: { Self.ranks($0, above: $1) }) else { return .empty }

        let nextChange = live.filter { !isWaiting($0) }.compactMap(\.expiresAt).min()
        return ActivityResolution(primary: primary, nextChange: nextChange)
    }

    /// Ordering, most important first:
    /// 1. Priority class.
    /// 2. Transient beats ongoing in the same class (a brief interruption, then back).
    /// 3. Most recently started.
    /// 4. ID, so the order is stable and never flickers between equal candidates.
    static func ranks(_ a: LiveActivity, above b: LiveActivity) -> Bool {
        if a.priority != b.priority { return a.priority > b.priority }
        if a.isTransient != b.isTransient { return a.isTransient }

        if a.startedAt != b.startedAt { return a.startedAt > b.startedAt }
        return a.id.description < b.id.description
    }
}
