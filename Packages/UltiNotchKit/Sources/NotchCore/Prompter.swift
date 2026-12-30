import Foundation

/// Where a prompter is in its script. Like `MediaTrack`, it remembers "this line at this time",
/// so nothing counts along and changing the speed never makes the text jump.
public struct Prompter: Equatable, Sendable {
    public private(set) var lines: [String] = []
    /// Words a minute. Talking calmly is about 130.
    public private(set) var speed: Double
    private var wordsPerLine = 1.0
    private var place = 0.0
    private var since: Date?

    public static let speeds = 60...260

    public init(speed: Double = 130) { self.speed = speed }

    public var isRunning: Bool { since != nil }
    private var linesPerSecond: Double { speed / 60 / wordsPerLine }

    /// The line being read, with the part of it that has gone by. Ends at the number of lines.
    public func line(at now: Date) -> Double {
        min(Double(lines.count), place + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0) * linesPerSecond)
    }

    public func secondsLeft(at now: Date) -> Double { (Double(lines.count) - line(at: now)) / linesPerSecond }

    /// Starts over when it was at the end.
    public mutating func play(at now: Date) {
        guard !lines.isEmpty, since == nil else { return }
        if place >= Double(lines.count) { place = 0 }
        since = now
    }

    public mutating func pause(at now: Date) {
        place = line(at: now)
        since = nil
    }

    /// Back to the first line, running or not as before.
    public mutating func restart(at now: Date) {
        place = 0
        if since != nil { since = now }
    }

    public mutating func setSpeed(_ new: Double, at now: Date) {
        settle(at: now)
        speed = min(max(new, Double(Self.speeds.lowerBound)), Double(Self.speeds.upperBound))
    }

    /// The same words broken in other places, after the letters got bigger, stay about where they were.
    public mutating func setLines(_ new: [String], at now: Date) {
        let done = lines.isEmpty ? 0 : line(at: now) / Double(lines.count)
        settle(at: now)
        lines = new
        place = done * Double(new.count)
        // Chinese and Japanese have no spaces to count words by.
        let words = new.reduce(0.0) { $0 + max(Double($1.split(separator: " ").count), Double($1.count) / 9) }
        wordsPerLine = new.isEmpty ? 1 : max(1, words / Double(new.count))
    }

    private mutating func settle(at now: Date) {
        place = line(at: now)
        if since != nil { since = now }
    }

    /// Breaks text into lines that fit. Each different word is measured once, so an hour's script is quick.
    public static func wrap(_ text: String, width: Double, measure: (String) -> Double) -> [String] {
        var known: [Substring: Double] = [:]
        func size(_ word: Substring) -> Double {
            if let size = known[word] { return size }
            let size = measure(String(word))
            known[word] = size
            return size
        }
        let space = measure(" ")
        var lines: [String] = []
        for paragraph in text.trimmingCharacters(in: .whitespacesAndNewlines).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var line = "", used = 0.0
            for word in paragraph.split(whereSeparator: \.isWhitespace) {
                let wide = size(word)
                if !line.isEmpty, used + space + wide <= width {
                    line += " " + word
                    used += space + wide
                    continue
                }
                if !line.isEmpty { lines.append(line) }
                (line, used) = (String(word), wide)
                guard wide > width else { continue }
                // Longer than a line: a web address, or a language without spaces.
                (line, used) = ("", 0)
                for letter in word {
                    let one = size(Substring(String(letter)))
                    if !line.isEmpty, used + one > width {
                        lines.append(line)
                        (line, used) = ("", 0)
                    }
                    line.append(letter)
                    used += one
                }
            }
            lines.append(line)
        }
        return lines == [""] ? [] : lines
    }
}
