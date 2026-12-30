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

    /// Places read from the running app: four tiles 111 wide, 119 apart, the first at 278.
    @Test func aDropFindsItsTile() {
        let area = CGRect(x: 262, y: 31, width: 500, height: 117)
        for (i, x) in [278, 397, 516, 635].enumerated() {
            for point in [CGPoint(x: x + 1, y: 38), CGPoint(x: x + 55, y: 85), CGPoint(x: x + 110, y: 133)] {
                #expect(DropTiles.index(at: point, in: area, count: 4) == i)
            }
            #expect(DropTiles.index(at: CGPoint(x: x - 4, y: 85), in: area, count: 4) == nil)
        }
        #expect(DropTiles.index(at: CGPoint(x: 571, y: 20), in: area, count: 4) == nil)
        #expect(DropTiles.index(at: CGPoint(x: 750, y: 85), in: area, count: 4) == nil)
        #expect(DropTiles.index(at: CGPoint(x: 571, y: 85), in: area, count: 0) == nil)
        #expect(DropTiles.index(at: CGPoint(x: 700, y: 85), in: area, count: 1) == 0)
    }

    @Test func snapsToTheRightPartOfTheScreen() {
        let usable = CGRect(x: 0, y: 80, width: 1500, height: 880)
        let topRight = snappedFrame(zone: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), usable: usable)
        #expect(topRight == CGRect(x: 750, y: 520, width: 750, height: 440))
    }

    @Test func recognisesWindowDrags() {
        func window(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 400) -> CGRect { CGRect(x: x, y: y, width: width, height: 300) }
        var d = WindowDragDetector()
        let first = d.isWindowDrag(mouse: CGPoint(x: 100, y: 100), window: window(50, 90))
        let moved = d.isWindowDrag(mouse: CGPoint(x: 140, y: 60), window: window(88, 52))
        #expect(!first && moved)
        // Held against the menu bar, the window stops and the pointer goes on.
        let clamped = d.isWindowDrag(mouse: CGPoint(x: 500, y: 0), window: window(88, 38))
        #expect(clamped)
        d.reset()
        _ = d.isWindowDrag(mouse: .zero, window: window(0, 0))
        let selectingText = d.isWindowDrag(mouse: CGPoint(x: 90, y: 0), window: window(0, 0))
        #expect(!selectingText)
    }

    @Test func tellsResizingFromATiledWindowPickedUp() {
        var d = WindowDragDetector()
        // The left edge follows the pointer, but so does the size.
        for x in stride(from: 100.0, to: 0, by: -10) {
            let resizing = d.isWindowDrag(mouse: CGPoint(x: x, y: 50), window: CGRect(x: x, y: 0, width: 500 - x, height: 300))
            #expect(!resizing)
        }
        d.reset()
        // macOS gives a tiled window its old size back, then it follows.
        _ = d.isWindowDrag(mouse: CGPoint(x: 900, y: 50), window: CGRect(x: 0, y: 38, width: 1512, height: 900))
        _ = d.isWindowDrag(mouse: CGPoint(x: 905, y: 55), window: CGRect(x: 700, y: 43, width: 500, height: 400))
        let pickedUp = d.isWindowDrag(mouse: CGPoint(x: 935, y: 75), window: CGRect(x: 730, y: 63, width: 500, height: 400))
        #expect(pickedUp)
    }

    @Test func bigWindowsStayOnTheScreen() {
        let usable = CGRect(x: 0, y: 80, width: 1500, height: 860)
        let right = snappedFrame(zone: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), usable: usable)
        #expect(fittedOrigin(size: CGSize(width: 1000, height: 860), zone: right, usable: usable) == CGPoint(x: 500, y: 80))
        let bottom = snappedFrame(zone: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), usable: usable)
        #expect(fittedOrigin(size: CGSize(width: 750, height: 600), zone: bottom, usable: usable) == CGPoint(x: 0, y: 80))
        #expect(fittedOrigin(size: right.size, zone: right, usable: usable) == right.origin)
    }

    @Test func parsesLyrics() {
        let lines = Lyrics.parse("[ar:Someone]\n[00:12.50] First\n[00:20.00][01:00.00] Again\n[00:15.00]\nplain")
        #expect(lines.map(\.time) == [12.5, 15, 20, 60])
        #expect(lines[0].text == "First" && lines[3].text == "Again")
        #expect(Lyrics.currentIndex(lines, at: 5) == nil)
        #expect(Lyrics.currentIndex(lines, at: 21) == 2)
        #expect(Lyrics.untilNext(lines, at: 5) == 7.25 && Lyrics.untilNext(lines, at: 21) == 38.75 && Lyrics.untilNext(lines, at: 60) == nil)
    }

    @Test func untimedLyricsMoveThroughTheSong() {
        let lines = Lyrics.estimated("One\r\nTwo two two\n\nLast", duration: 200)
        #expect(lines.map(\.text) == ["One", "Two two two", "", "Last"])
        #expect(lines[0].time == 12 && lines.map(\.time) == lines.map(\.time).sorted() && lines[3].time < 184)
        #expect(Lyrics.currentIndex(lines, at: 0) == nil && Lyrics.currentIndex(lines, at: 199) == 3)
    }

    @Test func offersOnlyUsefulFormats() {
        #expect(ConversionFormat.options(forExtension: "HEIC") == [.jpg, .png, .pdf])
        #expect(ConversionFormat.options(forExtension: "jpeg") == [.png, .heic, .pdf])
        #expect(ConversionFormat.options(forExtension: "PDF") == [.jpg, .png])
        #expect(ConversionFormat.options(forExtension: "docx") == [.pdf])
        #expect(ConversionFormat.options(forExtension: "xlsx").isEmpty)
        let files = { (names: [String]) in names.map { URL(fileURLWithPath: "/x/" + $0) } }
        #expect(ConversionFormat.problem(with: files(["a.pdf", "b.PDF"])) == nil)
        #expect(ConversionFormat.problem(with: files(["a.xlsx"])) == "Can't convert XLSX files")
        #expect(ConversionFormat.problem(with: files(["a.pdf", "b.docx"])) == "Convert these one kind at a time")
        let mixed = ["/a.png", "/b.mov"].map { URL(fileURLWithPath: $0) }
        #expect(ConversionFormat.common(to: mixed).isEmpty)
    }
}
