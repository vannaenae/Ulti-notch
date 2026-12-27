import NotchModuleKit
import SwiftUI
import Testing
@testable import Modules

@Suite("First-party modules")
@MainActor
struct ModulesTests {
    @Test func descriptorsFollowProductRules() {
        let all = [MediaModule.descriptor, BatteryModule.descriptor, ShelfModule.descriptor, ClipboardModule.descriptor,
                   CalendarModule.descriptor, TimerModule.descriptor, MirrorModule.descriptor, HUDModule.descriptor,
                   WindowSnapModule.descriptor, LockScreenModule.descriptor, HeadphonesModule.descriptor,
                   DownloadsModule.descriptor, MicModule.descriptor, GranolaModule.descriptor, AgentsModule.descriptor,
                   ControlsModule.descriptor, NoteModule.descriptor, RemindersModule.descriptor]
        for descriptor in all {
            #expect(descriptor.validationIssues.isEmpty, "\(descriptor.id)")
        }
        #expect(Set(all.map(\.id)).count == all.count)
    }

    @Test func headphones() {
        #expect(HeadphonesModule.symbol(for: "Sam’s AirPods Pro") == "airpodspro")
        #expect(HeadphonesModule.symbol(for: "WH-1000XM5") == "headphones")
        #expect(HeadphonesModule.content(for: .init(name: "Buds", battery: 0.15)).trailing == .text("15%", tint: .critical))
        #expect(HeadphonesModule.content(for: .init(name: "Buds")).trailing == .symbol("checkmark", tint: .positive))
    }

    @Test func finishedDownloadsAreKept() throws {
        let defaults = try #require(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let module = DownloadsModule(defaults: defaults)
        let film = URL(fileURLWithPath: "/d/film.mp4")
        module.show(.running(count: 1, fraction: 0.5))
        #expect(module.running?.percent == 50 && module.finished.isEmpty)
        module.show(.running(count: 0, fraction: nil))
        module.show(.finished(name: "film.mp4", file: film))
        module.show(.finished(name: "notes.pdf", file: URL(fileURLWithPath: "/d/notes.pdf")))
        // Again, so it moves to the top rather than being there twice.
        module.show(.finished(name: "film.mp4", file: film))
        #expect(module.running == nil && module.finished.map(\.name) == ["film.mp4", "notes.pdf"])
        #expect(DownloadsModule(defaults: defaults).finished == module.finished)
        for n in 0..<30 { module.show(.finished(name: "\(n)", file: nil)) }
        #expect(module.finished.count == DownloadsModule.limit.value && module.finished.first?.name == "29")
        module.clear()
        #expect(DownloadsModule(defaults: defaults).finished.isEmpty)
    }

    @Test func timerCommandsUseTheLengthsInSettings() async {
        UserDefaults.standard.set(40, forKey: "timer.focus")
        defer { UserDefaults.standard.removeObject(forKey: "timer.focus") }
        #expect(TimerModule.descriptor.commands.map(\.id) == TimerModule.presets.map(\.id) + ["cancel"])
        let module = TimerModule()
        await module.perform(command: "Focus")
        #expect(module.total == 2400 && module.end != nil)
        await module.perform(command: "cancel")
        #expect(module.end == nil)
    }

    @Test func keepAwakeCommands() async {
        #expect(ControlsModule.descriptor.commands.map(\.id).filter { $0.hasPrefix("awake") } == ["awake", "awake.60", "awake.120"])
        let module = ControlsModule()
        await module.perform(command: "awake")
        #expect(module.isAwake && module.keepAwake.end == nil && module.activity != nil)
        await module.perform(command: "awake")
        #expect(!module.isAwake && module.activity == nil)
        await module.perform(command: "awake.60")
        #expect(module.keepAwake.shortTimeLeft(at: Date()) == "1h")
        await module.perform(command: "awake.120")
        #expect(module.keepAwake.shortTimeLeft(at: Date()) == "2h")
        // Switching the feature off lets the Mac sleep.
        await module.deactivate()
        #expect(!module.isAwake && module.activity == nil)
    }

    @Test func noteIsSavedClearedAndBroughtBack() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Ulti Notch/note.txt")
        func reopened() -> String {
            let module = NoteModule(file: file)
            module.load()
            return module.text
        }
        let note = NoteModule(file: file)
        note.load()
        #expect(note.text.isEmpty)
        note.text = "Buy oat milk\nand eggs"
        note.save()
        #expect(reopened() == "Buy oat milk\nand eggs")
        note.clear()
        note.save()
        #expect(note.cleared != nil && reopened().isEmpty)
        note.undoClear()
        note.save()
        #expect(note.cleared == nil && reopened() == "Buy oat milk\nand eggs")
    }

    @Test func tickingAReminderTwiceTakesItBack() {
        let module = RemindersModule()
        let item = ReminderItem(id: "1", title: "Pay rent")
        module.toggle(item)
        #expect(module.ticked["1"] != nil)
        module.toggle(item)
        #expect(module.ticked.isEmpty)
    }

    @Test func hexColours() {
        #expect(Color(hex: "#fff") != nil)
        #expect(Color(hex: "#FF8800") != nil)
        #expect(Color(hex: "#FF880080") != nil)
        #expect(Color(hex: "FF8800") == nil)
        #expect(Color(hex: "#GG0000") == nil)
    }
}
