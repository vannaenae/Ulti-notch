import Foundation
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
