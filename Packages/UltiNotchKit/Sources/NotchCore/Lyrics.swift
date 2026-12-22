import Foundation

public struct LyricLine: Equatable, Sendable, Identifiable {
    public let time: Double
    public let text: String
    public var id: Double { time }
    public init(time: Double, text: String) {
        self.time = time
        self.text = text
    }
}

public enum Lyrics {
    /// Parses LRC: "[01:02.50] words", several stamps per line allowed, tags skipped.
    public static func parse(_ lrc: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw), times: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { times.append(m * 60 + s) }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: text) }
        }
        return lines.sorted { $0.time < $1.time }
    }

    /// Index of the line being sung, nil before the first.
    public static func currentIndex(_ lines: [LyricLine], at position: Double) -> Int? {
        // A touch early reads better than late.
        lines.lastIndex { $0.time <= position + 0.25 }
    }
}
