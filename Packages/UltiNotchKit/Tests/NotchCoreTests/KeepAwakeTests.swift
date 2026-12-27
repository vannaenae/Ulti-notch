import Foundation
import Testing
@testable import NotchCore

@Suite("Keep awake")
struct KeepAwakeTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func onBattery(_ percent: Int) -> KeepAwake {
        var awake = KeepAwake()
        awake.percent = percent
        awake.isPluggedIn = false
        awake.lowPercent = 20
        return awake
    }

    @Test func endsAtItsTimeAndOnlyOnce() {
        var awake = KeepAwake()
        awake.start(minutes: 30, now: t0)
        var ending = awake.check(at: t0.addingTimeInterval(1799))
        #expect(ending == nil)
        #expect(awake.isOn)
        ending = awake.check(at: t0.addingTimeInterval(1800))
        #expect(ending == .timeUp)
        #expect(!awake.isOn && awake.end == nil)
        ending = awake.check(at: t0.addingTimeInterval(1801))
        #expect(ending == nil)
    }

    @Test func endsWhenTheMacSleptPastIt() {
        var awake = KeepAwake()
        awake.start(minutes: 60, now: t0)
        #expect(awake.secondsLeft(at: t0.addingTimeInterval(90_000)) == 0)
        let ending = awake.check(at: t0.addingTimeInterval(90_000))
        #expect(ending == .timeUp)
    }

    @Test func withoutATimeItGoesOnUntilStopped() {
        var awake = KeepAwake()
        awake.start(minutes: nil, now: t0)
        let ending = awake.check(at: t0.addingTimeInterval(1_000_000))
        #expect(ending == nil)
        #expect(awake.isOn && awake.shortTimeLeft(at: t0) == nil)
        awake.stop()
        #expect(!awake.isOn)
    }

    @Test func startingAgainReplacesTheTime() {
        var awake = KeepAwake()
        awake.start(minutes: 30, now: t0)
        awake.start(minutes: 120, now: t0)
        let ending = awake.check(at: t0.addingTimeInterval(1800))
        #expect(ending == nil)
        #expect(awake.end == t0.addingTimeInterval(7200))
        awake.start(minutes: nil, now: t0)
        #expect(awake.end == nil && awake.began == nil)
    }

    @Test func stopsWhenTheBatteryGetsLow() {
        var awake = onBattery(21)
        awake.start(minutes: nil, now: t0)
        var ending = awake.check(at: t0)
        #expect(ending == nil)
        awake.percent = 20
        ending = awake.check(at: t0)
        #expect(ending == .lowBattery)
        #expect(!awake.isOn)
    }

    @Test func lowBatteryDoesNotMatterWhenPluggedInSwitchedOffOrMissing() {
        var pluggedIn = onBattery(5)
        pluggedIn.isPluggedIn = true
        var switchedOff = onBattery(50)
        switchedOff.lowPercent = nil
        var desktop = onBattery(50)
        desktop.percent = nil
        for var awake in [pluggedIn, switchedOff, desktop] {
            awake.start(minutes: nil, now: t0)
            if awake.percent != nil { awake.percent = 5 }
            let ending = awake.check(at: t0)
            #expect(ending == nil)
            #expect(awake.isOn)
        }
    }

    @Test func startedWhileLowItGoesOnUntilPluggedInAndLowAgain() {
        var awake = onBattery(15)
        awake.start(minutes: nil, now: t0)
        var ending = awake.check(at: t0)
        #expect(ending == nil)
        awake.percent = 8
        ending = awake.check(at: t0)
        #expect(ending == nil)
        awake.isPluggedIn = true
        awake.percent = 60
        ending = awake.check(at: t0)
        #expect(ending == nil)
        awake.isPluggedIn = false
        ending = awake.check(at: t0)
        #expect(ending == nil)
        awake.percent = 20
        ending = awake.check(at: t0)
        #expect(ending == .lowBattery)
        // The user asks again, so it's allowed again.
        awake.start(minutes: 60, now: t0)
        ending = awake.check(at: t0)
        #expect(ending == nil)
        ending = awake.check(at: t0.addingTimeInterval(3600))
        #expect(ending == .timeUp)
    }

    @Test func timeLeftIsShort() {
        var awake = KeepAwake()
        awake.start(minutes: 120, now: t0)
        #expect(awake.shortTimeLeft(at: t0) == "2h")
        #expect(awake.shortTimeLeft(at: t0.addingTimeInterval(48 * 60)) == "1h 12m")
        #expect(awake.shortTimeLeft(at: t0.addingTimeInterval(96 * 60)) == "24 min")
        #expect(awake.shortTimeLeft(at: t0.addingTimeInterval(96 * 60 + 30)) == "24 min")
        #expect(awake.shortTimeLeft(at: t0.addingTimeInterval(7199)) == "1 min")
    }
}
