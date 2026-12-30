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

/// What a lyrics site says about one recording.
public struct LyricsEntry: Decodable, Sendable {
    public var duration: Double?
    public var syncedLyrics: String?
    public var plainLyrics: String?
    public var instrumental: Bool?
}

/// Lyrics for a song: timed lines, or just the words when nobody has timed them.
public struct FoundLyrics: Equatable, Sendable {
    public var lines: [LyricLine] = []
    public var plain: String?
    /// The site knows the song and it has no words, which isn't the same as not finding any.
    public var isInstrumental = false
    public init(lines: [LyricLine] = [], plain: String? = nil, isInstrumental: Bool = false) {
        self.lines = lines
        self.plain = plain
        self.isInstrumental = isInstrumental
    }
}

public enum Lyrics {
    /// Timed lyrics only fit a recording of the same length; plain words fit any.
    public static func pick(_ entries: [LyricsEntry], duration: Double?) -> FoundLyrics {
        func gap(_ e: LyricsEntry) -> Double { duration.flatMap { d in e.duration.map { abs($0 - d) } } ?? 0 }
        let ranked = entries.sorted { gap($0) < gap($1) }
        for entry in ranked where gap(entry) <= 3 {
            let lines = parse(entry.syncedLyrics ?? "")
            if !lines.isEmpty { return FoundLyrics(lines: lines) }
        }
        if let plain = ranked.lazy.compactMap(\.plainLyrics).first(where: { !$0.isEmpty }) { return FoundLyrics(plain: plain) }
        // Only this very recording: a karaoke version of a song with words says so too.
        return FoundLyrics(isInstrumental: ranked.contains { $0.instrumental == true && gap($0) <= 3 })
    }

    /// Players add "- Remastered 2011" or "(feat. Someone)"; lyrics are filed under the plain title.
    public static func plainTitle(_ title: String) -> String {
        let extras = "feat|ft\\.|remaster|version|edit|mix|live|mono|stereo|deluxe|official|audio|video|lyric"
        let short = title
            .replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*(\(extras))[^\\)\\]]*[\\)\\]]", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+[-–]\\s+.*(\(extras)).*$", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? title : short
    }

    /// "Coldplay - Topic" and "A, B" become the first artist's name.
    public static func plainArtist(_ artist: String) -> String {
        let first = artist.replacingOccurrences(of: " - Topic", with: "").split(separator: ",").first.map(String.init) ?? artist
        return first.trimmingCharacters(in: .whitespaces)
    }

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

    /// A guess for words nobody has timed: spread over the song, longer lines taking longer.
    /// Good enough to keep the right part in view, not to say which line is being sung.
    public static func estimated(_ plain: String, duration: Double) -> [LyricLine] {
        let lines = plain.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let weights = lines.map { Double($0.count) + 12 }
        // Most songs have a few seconds without words at both ends.
        let start = duration * 0.06, singing = duration * 0.86, total = weights.reduce(0, +)
        var sung = 0.0
        return zip(lines, weights).map { line, weight in
            defer { sung += weight }
            return LyricLine(time: start + singing * sung / total, text: line)
        }
    }

    /// Seconds of song until the next line, nil after the last.
    public static func untilNext(_ lines: [LyricLine], at position: Double) -> Double? {
        let next = currentIndex(lines, at: position).map { $0 + 1 } ?? 0
        return lines.indices.contains(next) ? lines[next].time - 0.25 - position : nil
    }

    /// Index of the line being sung, nil before the first.
    public static func currentIndex(_ lines: [LyricLine], at position: Double) -> Int? {
        // A touch early reads better than late.
        lines.lastIndex { $0.time <= position + 0.25 }
    }
}
