import Foundation

/// When "Keep awake" ends: at the chosen time, or when the battery gets low. Has no clock of
/// its own, so the rules can be tested; the Controls module holds the Mac awake while it's on.
public struct KeepAwake: Equatable, Sendable {
    public enum Ending: Sendable { case timeUp, lowBattery }

    public private(set) var isOn = false
    /// When the chosen time began and ends. Both nil for "until I stop it".
    public private(set) var began: Date?
    public private(set) var end: Date?

    /// Nil on a Mac without a battery.
    public var percent: Int?
    public var isPluggedIn = true
    /// Stop at or below this. Nil when the user switched that off.
    public var lowPercent: Int?
    /// Started while already low: the user knows, so go on until it has been plugged in.
    private var ignoresLow = false

    public init() {}

    private var isLow: Bool {
        guard let percent, let lowPercent, !isPluggedIn else { return false }
        return percent <= lowPercent
    }

    /// Without minutes it goes on until stopped. While on, this replaces the time.
    public mutating func start(minutes: Int?, now: Date) {
        isOn = true
        began = minutes == nil ? nil : now
        end = minutes.map { now.addingTimeInterval(Double($0) * 60) }
        ignoresLow = isLow
    }

    public mutating func stop() {
        isOn = false
        began = nil
        end = nil
        ignoresLow = false
    }

    /// Call when the time may be up or the battery changed. Says why, if it just ended.
    public mutating func check(at now: Date) -> Ending? {
        if isPluggedIn { ignoresLow = false }
        guard isOn else { return nil }
        if let end, now >= end {
            stop()
            return .timeUp
        }
        if isLow, !ignoresLow {
            stop()
            return .lowBattery
        }
        return nil
    }

    public func secondsLeft(at now: Date) -> Double? { end.map { max(0, $0.timeIntervalSince(now)) } }

    /// "1h 12m", "2h" or "24 min". Nil when there's no set time.
    public func shortTimeLeft(at now: Date) -> String? {
        guard let left = secondsLeft(at: now) else { return nil }
        // Rounds up, but forgives a second, so an hour that just started isn't "1h 1m".
        let minutes = max(1, Int(((left - 1) / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
