import Foundation

/// A headline that appears letter by letter.
public struct Typing: Hashable, Sendable, Codable {
    public var start: Date
    /// Letters a second.
    public var speed: Double

    public init(start: Date, speed: Double) {
        self.start = start
        self.speed = speed
    }

    public func letters(at now: Date) -> Int { max(0, Int(now.timeIntervalSince(start) * speed)) }
    public func duration(of text: String) -> Double { Double(text.count) / speed }
}

/// A time of day, the same every day.
public enum DailyTime {
    /// The next time it's this many minutes past midnight. A day that skips it, when the clocks change, uses the first moment after.
    public static func next(_ minutes: Int, after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: minutes / 60, minute: minutes % 60), matchingPolicy: .nextTime)
    }
}

/// Paper falling from the notch. Where each piece is depends only on the time, so there's nothing to keep or clean up.
public enum Confetti {
    public static let duration = 2.4
    public static let count = 40

    public struct Piece: Equatable, Sendable {
        /// Points from the middle of the notch's lower edge. Down is positive.
        public var x: Double, y: Double
        /// Degrees.
        public var turn: Double
        public var opacity: Double
        public var colour: Int
    }

    public static func piece(_ i: Int, at time: Double, width: Double) -> Piece {
        let t = max(0, time - noise(i, 1) * 0.35)
        let start = (noise(i, 2) - 0.5) * width
        return Piece(x: start + (noise(i, 3) - 0.5) * 110 * t, y: -8 + (20 + noise(i, 4) * 50) * t + 55 * t * t / 2,
                     turn: noise(i, 5) * 360 + (noise(i, 6) - 0.5) * 720 * t,
                     opacity: min(1, max(0, (duration - time) / 0.8)), colour: Int(noise(i, 7) * 1000))
    }

    /// Always the same for the same numbers, between 0 and 1.
    private static func noise(_ i: Int, _ salt: Int) -> Double {
        let value = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }
}

/// What the open notch melts into from the black at the camera. All dark, so white words stay easy to read.
public enum IslandBackground: String, CaseIterable, Sendable {
    case black, midnight, forest, plum, cocoa

    public var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .black: (0, 0, 0)
        case .midnight: (0.06, 0.09, 0.2)
        case .forest: (0.04, 0.13, 0.1)
        case .plum: (0.14, 0.05, 0.17)
        case .cocoa: (0.15, 0.09, 0.05)
        }
    }

    /// The web's measure of how well white with this opacity reads on it. 4.5 is the usual least for small words.
    public func contrast(ofWhite opacity: Double) -> Double {
        func light(_ c: (Double, Double, Double)) -> Double {
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.0) + 0.7152 * linear(c.1) + 0.0722 * linear(c.2)
        }
        func mixed(_ v: Double) -> Double { v + (1 - v) * opacity }
        return (light((mixed(rgb.red), mixed(rgb.green), mixed(rgb.blue))) + 0.05) / (light((rgb.red, rgb.green, rgb.blue)) + 0.05)
    }
}
