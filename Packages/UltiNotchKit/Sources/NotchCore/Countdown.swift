import Foundation

/// When a countdown's ring needs drawing again. Few enough that a long timer costs next to nothing.
public enum Countdown {
    public static let lastSeconds: TimeInterval = 10

    /// 60 steps over its whole length, then every second at the end.
    public static func redraws(after now: Date, from start: Date, to end: Date) -> [Date] {
        let step = max(1, end.timeIntervalSince(start) / 60), last = end.addingTimeInterval(-lastSeconds)
        var dates = [now], next = now.addingTimeInterval(step)
        while next < last {
            dates.append(next)
            next = next.addingTimeInterval(step)
        }
        next = max(last, now.addingTimeInterval(1))
        while next < end {
            dates.append(next)
            next = next.addingTimeInterval(1)
        }
        return end > now ? dates + [end] : dates
    }

    /// Part that's left, 1...0.
    public static func left(at now: Date, from start: Date, to end: Date) -> Double {
        let total = end.timeIntervalSince(start)
        return total > 0 ? max(0, min(1, end.timeIntervalSince(now) / total)) : 0
    }

    /// Every other second of the last ten.
    public static func isDimmed(at now: Date, to end: Date) -> Bool {
        let left = end.timeIntervalSince(now)
        return left > 0 && left <= lastSeconds && Int(left.rounded()) % 2 == 1
    }
}
