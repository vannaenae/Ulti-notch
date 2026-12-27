import NotchModuleKit
import Services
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

    @Test func limitWarningWaitsForAQuestionAndComesOnce() async throws {
        let home = URL(fileURLWithPath: "/tmp/un-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        let keys = ["agents.claudeUsage", "agents.limitWarnings"]
        defer {
            try? FileManager.default.removeItem(at: home)
            for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        }
        let service = AgentService(folder: home.appending(path: "s"), home: home)
        try service.setConnected(true, .claude)
        let services = ServiceRegistry()
        services.register(AgentService.key) { service }
        let host = ModuleHost(services: services)
        try host.register(AgentsModule.registration)
        let id = AgentsModule.descriptor.id
        try await host.setEnabled(true, for: id)

        let request = UUID()
        let usage = ClaudeUsage(session: .init(percent: 85, resetsAt: Date().addingTimeInterval(3600)), week: nil, updatedAt: Date())
        service.messages.send(.event(AgentEvent(tool: .claude, session: "s", name: "PermissionRequest", project: "my-app", toolName: "Bash", detail: "ls"), request: request))
        service.messages.send(.usage(usage))
        let limit = LiveActivity.ID(module: id, key: "limit")
        #expect(host.resolution.primary?.id.key == "ask" && host.board.activities[limit] == nil)
        service.messages.send(.hungUp(request))
        #expect(host.resolution.primary?.id == limit)

        // Switched off and on, like a relaunch.
        try await host.setEnabled(false, for: id)
        try await host.setEnabled(true, for: id)
        service.messages.send(.usage(usage))
        #expect(host.board.activities[limit] == nil)
        try await host.setEnabled(false, for: id)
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
