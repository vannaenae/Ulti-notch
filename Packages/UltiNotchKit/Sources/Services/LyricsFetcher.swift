import Foundation
import NotchCore

/// Lyrics from LRCLIB, a free community database. Sends the song's title, artist,
/// album and length, nothing else, and only after the user turns lyrics on.
public enum LyricsFetcher {
    public static func request(for track: MediaTrack) -> URLRequest? {
        guard !track.artist.isEmpty else { return nil }
        var query = [("track_name", track.title), ("artist_name", track.artist)]
        if !track.album.isEmpty { query.append(("album_name", track.album)) }
        if let duration = track.duration { query.append(("duration", String(Int(duration)))) }
        return request("get", query)
    }

    /// Same song, looser match: any album, and the title without "Remastered" and the like.
    public static func searchRequest(for track: MediaTrack) -> URLRequest? {
        guard !track.artist.isEmpty else { return nil }
        return request("search", [("track_name", Lyrics.plainTitle(track.title)), ("artist_name", Lyrics.plainArtist(track.artist))])
    }

    /// Nil when the site can't be reached.
    public static func fetch(_ track: MediaTrack) async -> FoundLyrics? {
        guard let exact = request(for: track), let search = searchRequest(for: track) else { return FoundLyrics() }
        // The exact match needs the same album and length to the second, so it often misses.
        if let (data, status) = await load(exact), status == 200, let entry = try? JSONDecoder().decode(LyricsEntry.self, from: data) {
            let found = Lyrics.pick([entry], duration: nil)
            if !found.lines.isEmpty || found.isInstrumental { return found }
        }
        guard let (data, status) = await load(search), status == 200 else { return nil }
        return Lyrics.pick((try? JSONDecoder().decode([LyricsEntry].self, from: data)) ?? [], duration: track.duration)
    }

    private static func load(_ request: URLRequest) async -> (Data, Int)? {
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static func request(_ path: String, _ query: [(String, String)]) -> URLRequest? {
        guard var parts = URLComponents(string: "https://lrclib.net/api/\(path)") else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLComponents leaves "+" alone, but servers read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("UltiNotch", forHTTPHeaderField: "User-Agent")
        return request
    }
}
