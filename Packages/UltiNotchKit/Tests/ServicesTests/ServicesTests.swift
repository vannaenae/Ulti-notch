import AppKit
import IOKit.ps
import Testing
@testable import Services

@Suite("Services parsing")
struct ServicesTests {
    @Test func spotifyNotification() {
        let info: [AnyHashable: Any] = ["Player State": "Playing", "Name": "Song", "Artist": "Band", "Duration": 200_000, "Playback Position": 12.5]
        let track = NowPlayingService.parse(info, bundleID: "com.spotify.client")
        #expect(track?.title == "Song" && track?.isPlaying == true)
        #expect(track?.duration == 200 && track?.elapsed == 12.5)
    }

    @Test func pausedAndStopped() {
        #expect(NowPlayingService.parse(["Player State": "Paused", "Name": "Song"], bundleID: "x")?.isPlaying == false)
        #expect(NowPlayingService.parse(["Player State": "Stopped", "Name": "Song"], bundleID: "x") == nil)
        #expect(NowPlayingService.parse(["Player State": "Playing"], bundleID: "x") == nil)
    }

    @Test func splitsBridgeOutputIntoLines() {
        let buffer = LineBuffer()
        #expect(buffer.append(Data("{\"a\":".utf8)).isEmpty)
        #expect(buffer.append(Data("1}\n{\"b\":2}\n{".utf8)) == [Data("{\"a\":1}".utf8), Data("{\"b\":2}".utf8)])
        #expect(buffer.append(Data("}\n".utf8)) == [Data("{}".utf8)])
    }

    @Test func headphoneBatteryIsTheLowerBud() {
        let json = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Mouse":{"device_batteryLevelMain":"10%"}},{"AirPods Pro":{"device_batteryLevelLeft":"80%","device_batteryLevelRight":"74%","device_batteryLevelCase":"30%"}}]}]}"#.utf8)
        #expect(HeadphonesService.parseBattery(json, name: "AirPods Pro") == 0.74)
        #expect(HeadphonesService.parseBattery(json, name: "Other") == nil)
        #expect(HeadphonesService.parseBattery(Data(), name: "AirPods Pro") == nil)
    }

    @Test func granolaSignIn() async throws {
        #expect(SignInCallback.query(from: "GET /callback?code=a%20b&state=s HTTP/1.1\r\nHost: x") == ["code": "a b", "state": "s"])
        #expect(SignInCallback.query(from: "GET /favicon.ico HTTP/1.1") == nil)
        #expect(throws: (any Error).self) { try GranolaService.secureURL("http://example.com/token") }
        #expect(GranolaService.base64URL(Data([0xFB, 0xFF, 0xFE])) == "-__-")
    }

    @Test @MainActor func signInPageReachesTheApp() async throws {
        let callback = try SignInCallback()
        let port = try await callback.start()
        let visit = Task { try await URLSession.shared.data(from: URL(string: "http://localhost:\(port)/callback?code=x&state=y")!).0 }
        #expect(try await callback.wait() == ["code": "x", "state": "y"])
        #expect(String(decoding: try await visit.value, as: UTF8.self).contains("signed in"))
        callback.cancel()
    }

    @Test func downloadNames() {
        #expect(DownloadService.displayName(URL(fileURLWithPath: "/d/film.mp4.crdownload")) == "film.mp4")
        #expect(DownloadService.displayName(URL(fileURLWithPath: "/d/notes.pdf")) == "notes.pdf")
    }

    @Test func batteryDescription() {
        let s = PowerService.parse([
            kIOPSCurrentCapacityKey: 42,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: true,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
        ])
        #expect(s.hasBattery && s.isCharging && s.isPluggedIn)
        #expect(s.percentText == "42%")
    }
}

@Suite("Mac controls")
struct MacControlsTests {
    @Test func coloursAreWrittenForCSS() {
        #expect(MacControls.hex(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)) == "#FF8000")
        #expect(MacControls.hex(NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.2)) == "#000000")
    }

    @Test func shortcutNamesKeepTheirSpacesAndAppearOnce() {
        #expect(MacControls.names(in: "Connect VPN\n\nWork: start\nConnect VPN\n") == ["Connect VPN", "Work: start"])
    }
}
