import Foundation
import Testing
@testable import NotchCore

@Suite("Countdowns")
struct CountdownTests {
    private let start = Date(timeIntervalSince1970: 50_000)

    @Test(arguments: [5.0, 60, 600, 10_800])
    func ringRedrawsRarelyThenEverySecond(length: Double) {
        let end = start.addingTimeInterval(length)
        let dates = Countdown.redraws(after: start, from: start, to: end)
        #expect(dates.first == start && dates.last == end && dates.count <= 72)
        #expect(dates == dates.sorted() && Set(dates).count == dates.count)
        #expect(dates.filter { $0 > end.addingTimeInterval(-10) }.count >= min(5, Int(length)))
        // After a sleep past the end there's nothing left to draw.
        #expect(Countdown.redraws(after: end.addingTimeInterval(60), from: start, to: end).count == 1)
    }

    @Test func whatIsLeft() {
        let end = start.addingTimeInterval(100)
        #expect(Countdown.left(at: start.addingTimeInterval(25), from: start, to: end) == 0.75)
        #expect(Countdown.left(at: end.addingTimeInterval(5), from: start, to: end) == 0 && Countdown.left(at: start, from: start, to: start) == 0)
        let dimmed = (0...100).filter { Countdown.isDimmed(at: start.addingTimeInterval(Double($0)), to: end) }
        #expect(dimmed == [91, 93, 95, 97, 99])
    }

    @Test func backToBackMeetings() {
        func event(_ id: String, _ from: Double, _ to: Double, link: Bool = false, allDay: Bool = false) -> AgendaEvent {
            AgendaEvent(id: id, title: id, start: start + from * 60, end: start + to * 60, isAllDay: allDay, joinURL: link ? URL(string: "https://zoom.us/j/1") : nil)
        }
        let day = [event("holiday", 0, 1440, allDay: true), event("first", 5, 35), event("second", 35, 60), event("same time", 35, 60, link: true)]
        #expect(Agenda.startingSoon(day, now: start)?.id == "first")
        // Still in the first, but the next is near. Of two at once, the one with a link.
        #expect(Agenda.startingSoon(day, now: start + 30 * 60)?.id == "same time")
        #expect(Agenda.startingSoon(day.reversed(), now: start + 30 * 60)?.id == "same time")
        #expect(Agenda.startingSoon(day, now: start + 36 * 60) == nil)
        #expect(Agenda.nextCheck(day, now: start + 5 * 60) == start + 25 * 60)
    }
}
