import Foundation
import Testing
@testable import NotchCore

@Suite("Feature logic")
struct FeatureLogicTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func parsesBridgeLine() throws {
        let line = #"{"type":"track","title":"Song","artist":"Band","album":"LP","playing":true,"duration":200,"elapsed":10,"timestamp":1000000,"rate":1,"bundleID":"com.google.Chrome","artwork":"AQI="}"#
        let parsed = try #require(MediaTrack.parse(line: Data(line.utf8)))
        let track = try #require(parsed)
        #expect(track.title == "Song" && track.isPlaying && track.artwork == Data([1, 2]))
        #expect(track.position(at: t0.addingTimeInterval(5)) == 15)
        #expect(track.position(at: t0.addingTimeInterval(999)) == 200)
    }

    @Test func bridgeSilenceAndNoise() {
        #expect(MediaTrack.parse(line: Data(#"{"type":"track"}"#.utf8)) == .some(nil))
        let noise = MediaTrack.parse(line: Data("garbage".utf8))
        #expect(noise == nil)
    }

    @Test func pausedTrackDoesNotAdvance() {
        let t = MediaTrack(title: "a", isPlaying: false, elapsed: 7, elapsedAt: t0)
        #expect(t.position(at: t0.addingTimeInterval(60)) == 7)
    }

    @Test func formatsTime() {
        #expect(formatPlaybackTime(65) == "1:05")
        #expect(formatPlaybackTime(3671) == "1:01:11")
        #expect(formatPlaybackTime(.infinity) == "0:00")
    }

    @Test func accentPrefersColourOverGrey() throws {
        let c = try #require(accentColor(rgba: [128, 128, 128, 255, 128, 128, 128, 255, 200, 20, 20, 255]))
        #expect(c.red > c.green + 0.3)
        let black = try #require(accentColor(rgba: [0, 0, 0, 255]))
        #expect(black.red == 1)
    }

    @Test func decodesMediaKeys() throws {
        let down = try #require(HUDKey.decode(data1: (0 << 16) | (0x0A << 8)))
        #expect(down.key == .volumeUp && down.isDown)
        let up = try #require(HUDKey.decode(data1: (7 << 16) | (0x0B << 8)))
        #expect(up.key == .mute && !up.isDown)
        #expect(HUDKey.decode(data1: 16 << 16) == nil)
    }

    @Test func levelsStepOnAGrid() {
        #expect(steppedLevel(0.5, up: true, fine: false) == 0.5625)
        #expect(steppedLevel(0.51, up: false, fine: false) == 0.4375)
        #expect(steppedLevel(1, up: true, fine: false) == 1)
        #expect(steppedLevel(0, up: false, fine: true) == 0)
    }

    @Test func fullScreenNeedsMissingMenuBar() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 1000)
        let app = WindowInfo(layer: 0, frame: CGRect(x: 0, y: 32, width: 1500, height: 968))
        let menuBar = WindowInfo(layer: 24, frame: CGRect(x: 0, y: 0, width: 1500, height: 32))
        #expect(isFullScreen(windows: [app], screen: screen, topInset: 32))
        #expect(!isFullScreen(windows: [app, menuBar], screen: screen, topInset: 32))
        let small = WindowInfo(layer: 0, frame: CGRect(x: 100, y: 100, width: 800, height: 600))
        #expect(!isFullScreen(windows: [small], screen: screen, topInset: 32))
    }

    @Test func agendaCountsDownTenMinutesBefore() {
        let e = AgendaEvent(id: "1", title: "Standup", start: t0.addingTimeInterval(900), end: t0.addingTimeInterval(1800))
        #expect(Agenda.startingSoon([e], now: t0) == nil)
        #expect(Agenda.nextCheck([e], now: t0) == t0.addingTimeInterval(300))
        #expect(Agenda.startingSoon([e], now: t0.addingTimeInterval(301)) == e)
        #expect(Agenda.startingSoon([e], now: t0.addingTimeInterval(901)) == nil)
        #expect(Agenda.startingSoon([e], now: t0, lead: 1200) == e)
        #expect(Agenda.nextCheck([e], now: t0, lead: 300) == t0.addingTimeInterval(600))
    }

    @Test func joinsTheMeetingThatIsOnOrTheNextOne() {
        let link = URL(string: "https://zoom.us/j/1")
        func event(_ id: String, _ from: Double, _ to: Double, link: URL?) -> AgendaEvent {
            AgendaEvent(id: id, title: id, start: t0.addingTimeInterval(from * 60), end: t0.addingTimeInterval(to * 60), joinURL: link)
        }
        let running = event("running", -5, 55, link: link)
        let soon = event("soon", 20, 50, link: link)
        #expect(Agenda.toJoin([event("no link", 1, 30, link: nil), soon, running], now: t0) == running)
        #expect(Agenda.toJoin([soon], now: t0) == soon)
        // Still on, though the next one is nearer.
        #expect(Agenda.toJoin([running, soon], now: t0.addingTimeInterval(9 * 60)) == running)
        // The next one is about to start.
        #expect(Agenda.toJoin([running, soon], now: t0.addingTimeInterval(15 * 60)) == soon)
        #expect(Agenda.toJoin([event("over", -60, -1, link: link), event("tomorrow", 1440, 1500, link: link)], now: t0) == nil)
    }

    @Test func onlyMeetingAppsCountAsMeetings() {
        #expect(MeetingApps.contains("us.zoom.xos"))
        #expect(MeetingApps.contains("com.google.Chrome.helper"))
        #expect(MeetingApps.contains("com.apple.WebKit.GPU"))
        #expect(!MeetingApps.contains("com.electron.wispr-flow"))
        #expect(!MeetingApps.contains("com.granola.app"))
        #expect(!MeetingApps.contains(""))
    }

    @Test func lyricsSurviveRemastersAndOtherAlbums() {
        #expect(Lyrics.plainTitle("Yellow - Remastered 2011") == "Yellow")
        #expect(Lyrics.plainTitle("Stay (feat. Someone) [Official Video]") == "Stay")
        #expect(Lyrics.plainTitle("Alive (Again)") == "Alive (Again)")
        #expect(Lyrics.plainTitle("(Live)") == "(Live)")
        #expect(Lyrics.plainArtist("Coldplay - Topic") == "Coldplay")
        #expect(Lyrics.plainArtist("A, B") == "A")
        func entry(_ d: Double, _ synced: String?, _ plain: String? = nil) -> LyricsEntry { LyricsEntry(duration: d, syncedLyrics: synced, plainLyrics: plain) }
        let all = [entry(300, "[00:01.00] live"), entry(201, "[00:01.00] right"), entry(200, nil, "words")]
        #expect(Lyrics.pick(all, duration: 200).lines.map(\.text) == ["right"])
        #expect(Lyrics.pick(all, duration: 250) == FoundLyrics(plain: "words"))
        #expect(Lyrics.pick([], duration: 200) == FoundLyrics())
    }

    @Test func findsMeetingLinks() {
        #expect(Agenda.joinURL(in: [nil, "Docs https://example.com/a then https://us02web.zoom.us/j/123?pwd=x."])?.host == "us02web.zoom.us")
        #expect(Agenda.joinURL(in: ["https://meet.google.com/abc-defg-hij"]) != nil)
        #expect(Agenda.joinURL(in: ["https://zoom.us.evil.com/j/1", "no link"]) == nil)
    }

    @Test func wingsFollowContent() {
        let icon = ActivityContent(leading: .symbol("a"), trailing: .none, accessibilityLabel: "")
        let bar = ActivityContent(leading: .symbol("a"), trailing: .level(0.5), accessibilityLabel: "")
        #expect(icon.wingWidth < 40)
        #expect(bar.wingWidth > icon.wingWidth)
    }
}
