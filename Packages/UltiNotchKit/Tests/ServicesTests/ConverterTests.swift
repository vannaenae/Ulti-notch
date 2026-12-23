import AVFoundation
import AppKit
import NotchCore
import Testing
@testable import Services

/// Real conversions of real files, no mocks.
@Suite("File conversion")
struct ConverterTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func imagesConvertAndKeepTheirSize() async throws {
        let source = try folder().appendingPathComponent("photo.png")
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 48, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try try #require(rep.representation(using: .png, properties: [:])).write(to: source)
        for format in [ConversionFormat.jpg, .heic] {
            let result = try await FileConverter.convert(source, to: format)
            #expect(result.pathExtension == format.rawValue)
            let image = try #require(NSImageRep(contentsOf: result))
            #expect(image.pixelsWide == 64 && image.pixelsHigh == 48)
        }
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func soundsConvert() async throws {
        let result = try folder().appendingPathComponent("ping.aiff")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/System/Library/Sounds/Ping.aiff"), to: result)
        let converted = try await FileConverter.convert(result, to: .m4a)
        #expect(try await AVURLAsset(url: converted).load(.duration).seconds > 0.1)
    }

    @Test func brokenFilesFailCleanly() async throws {
        let bad = try folder().appendingPathComponent("bad.png")
        try Data("nope".utf8).write(to: bad)
        await #expect(throws: (any Error).self) { try await FileConverter.convert(bad, to: .jpg) }
    }

    @Test func playersAnswerInOneLineEach() {
        #expect(PlayerScript.parse("true\nspotify:track:abc") == .init(isShuffling: true, spotifyTrack: "spotify:track:abc"))
        #expect(PlayerScript.parse("false\rspotify:local:x") == .init(isShuffling: false, spotifyTrack: nil))
        #expect(PlayerScript.parse("false\n") == .init(isShuffling: false, spotifyTrack: nil))
    }

    @Test func likesGoToTheLibrary() {
        let request = SpotifyService.request("PUT", "me/library", "spotify:track:abc")
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.absoluteString == "https://api.spotify.com/v1/me/library?uris=spotify:track:abc")
        #expect(SpotifyService.isClientID(String(repeating: "a1", count: 16)))
        #expect(!SpotifyService.isClientID("https://example.com"))
    }

    @Test func lyricsRequestSendsOnlyTheSong() throws {
        let request = try #require(LyricsFetcher.request(for: MediaTrack(title: "A+B", artist: "Me & You", isPlaying: true, duration: 61.7)))
        #expect(request.url?.absoluteString == "https://lrclib.net/api/get?track_name=A%2BB&artist_name=Me%20%26%20You&duration=61")
        let search = LyricsFetcher.searchRequest(for: MediaTrack(title: "A - Remastered 2011", artist: "Me", album: "X", isPlaying: true, duration: 61))
        #expect(search?.url?.absoluteString == "https://lrclib.net/api/search?track_name=A&artist_name=Me")
        #expect(LyricsFetcher.request(for: MediaTrack(title: "Untitled video", isPlaying: true)) == nil)
    }
}
