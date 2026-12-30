import Foundation
import Testing
@testable import NotchCore

@Suite("Prompter, typewriter, party")
struct ShowtimeTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func wrapsWords() {
        let wrap = { (text: String, width: Double) in Prompter.wrap(text, width: width) { Double($0.count) } }
        #expect(wrap("one two three", 7) == ["one two", "three"])
        #expect(wrap("  one\n\ntwo \n", 7) == ["one", "", "two"])
        #expect(wrap("abcdefghij kl", 4) == ["abcd", "efgh", "ij", "kl"] || wrap("abcdefghij kl", 4) == ["abcd", "efgh", "ij kl"])
        #expect(wrap("abcdefghij k", 4).allSatisfy { $0.count <= 4 })
        #expect(wrap(" \n ", 7).isEmpty)
    }

    @Test func aLongScriptIsMeasuredOnce() {
        var asked = 0
        let lines = Prompter.wrap(String(repeating: "the same few words again and again ", count: 5000), width: 40) { asked += 1; return Double($0.count) }
        #expect(lines.count > 4000 && asked < 10)
    }

    @Test func prompterKeepsItsPlace() {
        var p = Prompter(speed: 120)
        p.play(at: now)
        #expect(!p.isRunning)
        p.setLines(Array(repeating: "one two three four", count: 10), at: now)
        p.play(at: now)
        // Two words a second, four to a line.
        #expect(p.line(at: now + 4) == 2 && p.secondsLeft(at: now) == 20)
        p.setSpeed(240, at: now + 4)
        #expect(p.line(at: now + 4) == 2 && p.line(at: now + 5) == 3)
        p.pause(at: now + 5)
        #expect(p.line(at: now + 500) == 3)
        p.setLines(Array(repeating: "one two", count: 20), at: now + 500)
        #expect(p.line(at: now + 500) == 6)
        p.play(at: now + 500)
        #expect(p.line(at: now + 9999) == 20)
        p.restart(at: now + 501)
        #expect(p.isRunning && p.line(at: now + 501) == 0)
        p.pause(at: now + 9999)
        p.play(at: now + 9999)
        #expect(p.line(at: now + 9999) == 0)
        p.setSpeed(9999, at: now)
        #expect(p.speed == 260)
    }

    @Test func typingAndDailyTime() throws {
        let typing = Typing(start: now, speed: 10)
        #expect(typing.letters(at: now - 1) == 0 && typing.letters(at: now + 0.55) == 5 && typing.duration(of: "12345") == 0.5)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 9, minute: 30)))
        #expect(DailyTime.next(10 * 60, after: day, calendar: calendar) == day + 1800)
        #expect(DailyTime.next(9 * 60 + 30, after: day, calendar: calendar) == day + 23 * 3600)
        // The clocks go forward from 1:00 to 2:00 that night.
        #expect(DailyTime.next(90, after: day, calendar: calendar) == day + 15.5 * 3600)
    }

    @Test func confettiFallsAndIsGone() {
        for i in 0..<Confetti.count {
            let start = Confetti.piece(i, at: 0, width: 200), end = Confetti.piece(i, at: Confetti.duration, width: 200)
            #expect(abs(start.x) <= 100 && start.y < 0 && start.opacity == 1)
            #expect(end.y > 50 && end.y < 340 && end.opacity == 0)
        }
    }

    @Test(arguments: IslandBackground.allCases)
    func wordsStayReadable(on background: IslandBackground) {
        #expect(background.contrast(ofWhite: 1) > 14 && background.contrast(ofWhite: 0.55) >= 4.5)
    }

    /// Nothing is announced over a prompter; what's worth noticing comes after it, most important first.
    @Test func newsWaitsForThePrompter() {
        var board = ActivityBoard()
        func put(_ key: String, _ priority: ActivityPriority, seconds: Double, peeks: Bool = true, at time: Date) {
            board.upsert(LiveActivity(id: .init(module: "a.b.c", key: key), priority: priority, lifetime: .transient(seconds: seconds),
                                      content: .init(leading: .none, trailing: .none, accessibilityLabel: key), requestsPeek: peeks), now: time)
        }
        board.hold(now: now)
        put("volume", .normal, seconds: 2, peeks: false, at: now + 1)
        // A volume bar goes as always.
        #expect(board.resolve(now: now + 2).nextChange == now + 3 && board.resolve(now: now + 4).primary?.id.key != "volume")
        put("download", .high, seconds: 4, at: now + 2)
        put("timer", .critical, seconds: 10, at: now + 3)
        board.pruneExpired(now: now + 300)
        #expect(board.resolve(now: now + 300).primary?.id.key == "timer" && board.resolve(now: now + 300).nextChange == nil)
        board.release(now: now + 300)
        #expect(board.resolve(now: now + 301).primary?.id.key == "timer")
        #expect(board.resolve(now: now + 311).primary?.id.key == "download")
        #expect(board.resolve(now: now + 315).primary == nil)
    }
}
