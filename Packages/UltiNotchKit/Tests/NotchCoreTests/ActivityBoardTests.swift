import Foundation
import Testing
@testable import NotchCore

@Suite("Live activity arbitration")
struct ActivityBoardTests {
    let media: ModuleID = "app.ultinotch.media"
    let battery: ModuleID = "app.ultinotch.battery"
    let downloads: ModuleID = "app.ultinotch.downloads"
    let calls: ModuleID = "app.ultinotch.calls"
    let hud: ModuleID = "app.ultinotch.hud"

    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    func activity(
        _ module: ModuleID,
        _ priority: ActivityPriority,
        key: String = "main",
        lifetime: ActivityLifetime = .ongoing
    ) -> LiveActivity {
        LiveActivity(
            id: .init(module: module, key: key),
            priority: priority,
            lifetime: lifetime,
            content: ActivityContent(leading: .none, trailing: .none, accessibilityLabel: module.rawValue)
        )
    }

    @Test func emptyBoardResolvesToNothing() {
        #expect(ActivityBoard().resolve(now: t0) == .empty)
    }

    @Test func higherClassWins() {
        var board = ActivityBoard()
        board.upsert(activity(battery, .background), now: t0)
        board.upsert(activity(media, .normal), now: t0)
        let r = board.resolve(now: t0)
        #expect(r.primary?.id.module == media)
    }

    @Test func criticalBeatsEverything() {
        var board = ActivityBoard()
        board.upsert(activity(calls, .critical), now: t0)
        board.upsert(activity(hud, .high, lifetime: .transient(seconds: 2)), now: t0.addingTimeInterval(1))
        #expect(board.resolve(now: t0.addingTimeInterval(1)).primary?.id.module == calls)
    }

    @Test func mostRecentWinsWithinAClass() {
        var board = ActivityBoard()
        board.upsert(activity(media, .normal), now: t0)
        board.upsert(activity(downloads, .normal), now: t0.addingTimeInterval(1))
        #expect(board.resolve(now: t0).primary?.id.module == downloads)
    }

    @Test func announcedOnceDespiteInterruptions() throws {
        var board = ActivityBoard(), announcements = Announcements()
        func isNew(after seconds: Double) throws -> Bool {
            let now = t0.addingTimeInterval(seconds)
            board.pruneExpired(now: now)
            let primary = try #require(board.resolve(now: now).primary)
            return announcements.isNew(primary)
        }
        let meeting = activity(calls, .normal), volume = activity(hud, .normal, lifetime: .transient(seconds: 2))
        board.upsert(meeting, now: t0)
        #expect(try isNew(after: 0))
        board.upsert(volume, now: t0.addingTimeInterval(1))
        #expect(try isNew(after: 1))
        #expect(try !isNew(after: 5))
        // The same brief one later is news again.
        board.upsert(volume, now: t0.addingTimeInterval(6))
        #expect(try isNew(after: 6))
        #expect(try !isNew(after: 10))
        // So is an ongoing one that went and came back.
        board.withdraw(meeting.id)
        board.upsert(meeting, now: t0.addingTimeInterval(11))
        #expect(try isNew(after: 11))
    }

    @Test func transientInterruptsThenExpires() {
        var board = ActivityBoard()
        board.upsert(activity(media, .normal), now: t0)
        board.upsert(activity(battery, .normal, key: "plugged", lifetime: .transient(seconds: 3)), now: t0)

        let during = board.resolve(now: t0.addingTimeInterval(1))
        #expect(during.primary?.id.module == battery)
        #expect(during.nextChange == t0.addingTimeInterval(3))

        let after = board.resolve(now: t0.addingTimeInterval(3))
        #expect(after.primary?.id.module == media)
        #expect(after.nextChange == nil)
    }

    @Test func updatingTransientExtendsItButKeepsStartTime() {
        var board = ActivityBoard()
        let volume = activity(hud, .high, key: "volume", lifetime: .transient(seconds: 1.5))
        board.upsert(volume, now: t0)
        board.upsert(volume, now: t0.addingTimeInterval(1))

        let stored = board.activities[volume.id]
        #expect(stored?.startedAt == t0)
        #expect(stored?.expiresAt == t0.addingTimeInterval(2.5))
        #expect(board.resolve(now: t0.addingTimeInterval(2)).primary?.id == volume.id)
    }

    @Test func publishingTheSameAgainChangesNothing() {
        var board = ActivityBoard()
        board.upsert(activity(downloads, .normal), now: t0)
        let before = board.resolve(now: t0)
        board.upsert(activity(downloads, .normal), now: t0.addingTimeInterval(1))
        #expect(board.resolve(now: t0.addingTimeInterval(1)) == before)
    }

    @Test func withdrawAllRemovesOnlyThatModule() {
        var board = ActivityBoard()
        board.upsert(activity(downloads, .low, key: "a"), now: t0)
        board.upsert(activity(downloads, .low, key: "b"), now: t0)
        board.upsert(activity(media, .normal), now: t0)
        board.withdrawAll(from: downloads)
        #expect(board.activities.count == 1)
        #expect(board.activities.keys.first?.module == media)
    }

    @Test func resolutionIsStableForEqualCandidates() {
        var board = ActivityBoard()
        board.upsert(activity(media, .normal, key: "b"), now: t0)
        board.upsert(activity(media, .normal, key: "a"), now: t0)
        let first = board.resolve(now: t0)
        for _ in 0..<20 {
            #expect(board.resolve(now: t0) == first)
        }
        #expect(first.primary?.id.key == "a")
    }
}
