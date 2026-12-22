import Foundation

/// What a player says is playing. Position is stored as "x seconds at time t", so the
/// scrubber moves without anyone polling the player.
public struct MediaTrack: Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var isPlaying: Bool
    public var duration: Double?
    public var elapsed: Double
    public var elapsedAt: Date
    public var rate: Double
    public var bundleID: String?
    public var artwork: Data?

    public init(
        title: String, artist: String = "", album: String = "", isPlaying: Bool,
        duration: Double? = nil, elapsed: Double = 0, elapsedAt: Date = Date(), rate: Double = 1,
        bundleID: String? = nil, artwork: Data? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.duration = duration
        self.elapsed = elapsed
        self.elapsedAt = elapsedAt
        self.rate = rate
        self.bundleID = bundleID
        self.artwork = artwork
    }

    public func isSameSong(as other: MediaTrack?) -> Bool {
        guard let other else { return false }
        return title == other.title && artist == other.artist && album == other.album
    }

    public func position(at now: Date) -> Double {
        let raw = isPlaying ? elapsed + max(0, now.timeIntervalSince(elapsedAt)) * rate : elapsed
        return min(max(0, raw), duration ?? .infinity)
    }

    /// One JSON line from the media bridge (Bridge/UltiMedia.m). `.some(nil)` means
    /// "nothing is playing", `nil` means the line wasn't a track update.
    public static func parse(line: Data, now: Date = Date()) -> MediaTrack?? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              json["type"] as? String == "track" else { return nil }
        guard let title = json["title"] as? String, !title.isEmpty else { return .some(nil) }
        func number(_ key: String) -> Double? { (json[key] as? NSNumber)?.doubleValue }
        let duration = number("duration").flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let rate = number("rate") ?? 1
        return MediaTrack(
            title: title,
            artist: json["artist"] as? String ?? "",
            album: json["album"] as? String ?? "",
            isPlaying: (json["playing"] as? NSNumber)?.boolValue ?? false,
            duration: duration,
            elapsed: number("elapsed") ?? 0,
            elapsedAt: number("timestamp").map(Date.init(timeIntervalSince1970:)) ?? now,
            rate: rate > 0 ? rate : 1,
            bundleID: json["bundleID"] as? String,
            artwork: (json["artwork"] as? String).flatMap { Data(base64Encoded: $0) }
        )
    }
}

public func formatPlaybackTime(_ seconds: Double) -> String {
    let s = seconds.isFinite ? max(0, Int(seconds)) : 0
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}

/// Picks one lively colour from artwork pixels (RGBA, 8 bit), bright enough to read on black.
public func accentColor(rgba: [UInt8]) -> (red: Double, green: Double, blue: Double)? {
    var sum = (0.0, 0.0, 0.0), total = 0.0
    for i in stride(from: 0, to: rgba.count - 3, by: 4) {
        let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
        let hi = max(r, g, b), lo = min(r, g, b)
        let saturation = hi > 0 ? (hi - lo) / hi : 0
        let weight = saturation * saturation * hi + 0.001
        sum = (sum.0 + r * weight, sum.1 + g * weight, sum.2 + b * weight)
        total += weight
    }
    guard total > 0 else { return nil }
    let c = (sum.0 / total, sum.1 / total, sum.2 / total)
    let peak = max(c.0, c.1, c.2)
    guard peak > 0.02 else { return (1, 1, 1) }
    let lift = max(1, 0.85 / peak)
    return (min(1, c.0 * lift), min(1, c.1 * lift), min(1, c.2 * lift))
}
