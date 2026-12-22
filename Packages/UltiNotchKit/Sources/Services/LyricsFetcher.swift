import Foundation
import NotchCore

/// Synced lyrics from LRCLIB, a free community database. Sends the song's title, artist,
/// album and length, nothing else, and only after the user turns lyrics on.
public enum LyricsFetcher {
    public static func request(for track: MediaTrack) -> URLRequest? {
        guard !track.artist.isEmpty, var parts = URLComponents(string: "https://lrclib.net/api/get") else { return nil }
        parts.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        if !track.album.isEmpty { parts.queryItems?.append(URLQueryItem(name: "album_name", value: track.album)) }
        if let duration = track.duration { parts.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(duration)))) }
        // URLComponents leaves "+" alone, but servers read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("UltiNotch", forHTTPHeaderField: "User-Agent")
        return request
    }

    public static func fetch(_ track: MediaTrack) async -> [LyricLine] {
        guard let request = request(for: track),
              let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let synced = json["syncedLyrics"] as? String else { return [] }
        return Lyrics.parse(synced)
    }
}
