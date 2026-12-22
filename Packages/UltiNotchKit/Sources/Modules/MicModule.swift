import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Shows when an app is using the microphone, and mutes it for every app at once.
@MainActor
@Observable
public final class MicModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.mic",
        name: "Microphone",
        summary: "Shows when an app is using your microphone. Open the notch to mute it in any call.",
        symbolName: "mic.fill",
        surfaces: [.compact],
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
        // Calls last; dictation and voice notes come and go. Don't flash for those.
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

    /// Mute button in the open island's header, there only while the microphone is in use.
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
