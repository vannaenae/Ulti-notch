import Foundation
@testable import NotchCore
import Testing

struct TrustTests {
    // MARK: Window snap never fights

    private let zone = CGRect(x: 0, y: 25, width: 700, height: 800)

    @Test func snapStopsOnceItsThere() {
        var tries = SnapTries()
        let first = tries.shouldMove(now: CGRect(x: 90, y: 90, width: 400, height: 300), wanted: zone)
        tries.moved(to: zone)
        let second = tries.shouldMove(now: zone.offsetBy(dx: 2, dy: -2), wanted: zone)
        #expect(first && !second)
    }

    @Test func snapGivesUpOnAWindowWithItsOwnSize() {
        // Won't go under 900 points, however often it's asked.
        var tries = SnapTries(), moves = 0
        let stubborn = CGRect(x: 0, y: 25, width: 900, height: 800)
        for _ in 0..<50 where tries.shouldMove(now: stubborn, wanted: zone) {
            moves += 1
            tries.moved(to: stubborn)
        }
        #expect(moves == 3)
    }

    @Test func snapEndsEvenIfAnotherAppKeepsMovingTheWindow() {
        var tries = SnapTries(), moves = 0
        for i in 0..<50 where tries.shouldMove(now: CGRect(x: 100 * (i + 1), y: 50, width: 400, height: 300), wanted: zone) {
            moves += 1
            tries.moved(to: zone)
        }
        #expect(moves <= SnapTries.waits.count + 1)
        #expect(SnapTries.waits.reduce(0, +) < 1.5)
    }

    // MARK: Shortcuts

    @Test func shortcutClashes() {
        let v = Shortcut(9, [.control, .option], "V"), taken = ["clipboard": v, "note": Shortcut(45, [.control, .option], "N")]
        func clash(_ s: Shortcut, for action: String = "timer", pages: Bool = true) -> ShortcutClash? { ShortcutClash.find(s, for: action, taken: taken, opensPages: pages) }
        #expect(clash(v) == .action("clipboard"))
        // Another keyboard names the key differently; it's the same key.
        #expect(clash(Shortcut(9, [.control, .option], "М")) == .action("clipboard"))
        #expect(clash(v, for: "clipboard") == nil)
        #expect(clash(Shortcut(20, [.control, .option], "3")) == .page(3))
        #expect(clash(Shortcut(20, [.control, .option], "3"), pages: false) == nil)
        #expect(clash(Shortcut(49, [.command], "Space")) == .macOS("Spotlight"))
        #expect(clash(Shortcut(8, [.command], "C")) == .everyApp("Copy"))
        #expect(clash(Shortcut(17, [.control, .option], "T")) == nil)
    }

    // MARK: The end of the welcome guide

    @Test func threeThingsThatWork() {
        let all = FirstThing.pick(Set(FirstThing.Ready.allCases), palette: "⌥Space").map(\.id)
        #expect(all == ["agents", "calendar", "palette"])
        #expect(FirstThing.pick([.music, .tray, .timer], palette: nil).map(\.id) == ["music", "tray", "timer"])
        #expect(FirstThing.pick([.tray], palette: "⌥Space").map(\.id) == ["tray", "palette"])
        #expect(FirstThing.pick([], palette: nil).isEmpty)
    }
}
