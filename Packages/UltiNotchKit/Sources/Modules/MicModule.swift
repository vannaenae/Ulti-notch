import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Shows while you're in a meeting, and mutes the microphone for every app at once.
@MainActor
@Observable
public final class MicModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.mic",
        name: "Meeting Mute",
        summary: "A mute button while you're in a meeting. Works in Zoom, Teams, FaceTime, Slack and browser calls.",
        symbolName: "mic.fill",
        surfaces: [.compact],
        commands: [CommandDescriptor(id: "mute", title: "Mute or unmute the microphone", keywords: ["call", "meeting", "silence"], symbolName: "mic.slash.fill")],
        services: [MicService.key.name],
        defaultPriority: .high,
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { MicModule() }
    }

    public private(set) var state = MicService.State()
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: MicService?
    @ObservationIgnored private var subscription: Int?
    @ObservationIgnored private var appearing: Task<Void, Never>?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(MicService.key) else { return }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.state)
    }

    public func deactivate() async {
        if let subscription { service?.changes.unsubscribe(subscription) }
        appearing?.cancel()
        subscription = nil
        service = nil
        context = nil
        state = .init()
    }

    private func update(_ new: MicService.State) {
        let wasLive = state.isLive
        state = new
        guard new.isLive else {
            appearing?.cancel()
            context?.withdraw(key: "mic")
            return
        }
        guard !wasLive else {
            if appearing == nil { publish() }
            return
        }
        // Calls last; a voice search in the browser comes and goes. Don't flash for that.
        appearing?.cancel()
        appearing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.appearing = nil
            self?.publish()
        }
    }

    private func publish() { context?.publish(key: "mic", content: Self.content(for: state)) }

    static func content(for state: MicService.State) -> ActivityContent {
        ActivityContent(leading: state.isMuted ? .symbol("mic.slash.fill", tint: .critical) : .symbol("mic.fill", tint: .warning),
                        trailing: .none, accessibilityLabel: state.isMuted ? "Microphone muted" : "Microphone in use")
    }

    func toggleMute() { service?.toggleMute() }

    /// From the keyboard there's no button to look at, so say what happened.
    public func perform(command id: String) async {
        guard id == "mute" else { return }
        let text: String
        if state.isLive || state.isMuted {
            toggleMute()
            text = state.isMuted ? "Microphone muted" : "Microphone on"
        } else {
            text = "You're not in a meeting"
        }
        context?.publish(key: "report", content: ActivityContent(
            leading: state.isMuted ? .symbol("mic.slash.fill", tint: .critical) : .symbol("mic.fill"), trailing: .none,
            accessibilityLabel: text, headline: text), priority: .high, lifetime: .transient(seconds: 2), requestsPeek: true)
    }

    /// Mute button in the open island's header, there only during a meeting.
    public func headerView() -> AnyView { AnyView(MicButton(module: self)) }
}

struct MicButton: View {
    let module: MicModule

    var body: some View {
        if module.state.isLive {
            IslandButton(module.state.isMuted ? "mic.slash.fill" : "mic.fill",
                         label: module.state.isMuted ? "Unmute microphone" : "Mute microphone", size: 11) { module.toggleMute() }
                .foregroundStyle(module.state.isMuted ? .red : .orange)
        }
    }
}
