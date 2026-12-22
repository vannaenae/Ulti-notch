import Foundation
import Testing
@testable import NotchCore

@Suite("Snap, lyrics, conversion")
struct VideoFeatureTests {
    @Test func layoutsTileTheScreen() {
        for layout in SnapLayout.all {
            #expect(abs(layout.zones.reduce(0) { $0 + $1.width * $1.height } - 1) < 0.0001, "\(layout.id)")
        }
    }

    @Test func everyDrawnZoneIsHittable() {
        let area = CGRect(x: 100, y: 40, width: 440, height: 90)
        for (i, layout) in SnapLayout.all.enumerated() {
            let tile = SnapPicker.tileFrame(i, in: area)
            #expect(area.contains(tile))
            for zone in layout.zones {
                let f = SnapPicker.zoneFrame(zone, in: tile)
                #expect(SnapPicker.zone(at: CGPoint(x: f.midX, y: f.midY), in: area) == zone)
            }
        }
        #expect(SnapPicker.zone(at: CGPoint(x: 0, y: 0), in: area) == nil)
    }

    @Test func snapsToTheRightPartOfTheScreen() {
        let usable = CGRect(x: 0, y: 80, width: 1500, height: 880)
        let topRight = snappedFrame(zone: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), usable: usable)
        #expect(topRight == CGRect(x: 750, y: 520, width: 750, height: 440))
    }

    @Test func recognisesWindowDrags() {
        var d = WindowDragDetector()
        let first = d.isWindowDrag(mouse: CGPoint(x: 100, y: 100), windowOrigin: CGPoint(x: 50, y: 90))
        let moved = d.isWindowDrag(mouse: CGPoint(x: 140, y: 60), windowOrigin: CGPoint(x: 88, y: 52))
        #expect(!first && moved)
        d.reset()
        _ = d.isWindowDrag(mouse: .zero, windowOrigin: .zero)
        let selectingText = d.isWindowDrag(mouse: CGPoint(x: 90, y: 0), windowOrigin: .zero)
        #expect(!selectingText)
    }

    @Test func parsesLyrics() {
        let lines = Lyrics.parse("[ar:Someone]\n[00:12.50] First\n[00:20.00][01:00.00] Again\n[00:15.00]\nplain")
        #expect(lines.map(\.time) == [12.5, 15, 20, 60])
        #expect(lines[0].text == "First" && lines[3].text == "Again")
        #expect(Lyrics.currentIndex(lines, at: 5) == nil)
        #expect(Lyrics.currentIndex(lines, at: 21) == 2)
    }

    @Test func offersOnlyUsefulFormats() {
        #expect(ConversionFormat.options(forExtension: "HEIC") == [.jpg, .png])
        #expect(ConversionFormat.options(forExtension: "jpeg") == [.png, .heic])
        #expect(ConversionFormat.options(forExtension: "txt").isEmpty)
        let mixed = ["/a.png", "/b.mov"].map { URL(fileURLWithPath: $0) }
        #expect(ConversionFormat.common(to: mixed).isEmpty)
    }
}
