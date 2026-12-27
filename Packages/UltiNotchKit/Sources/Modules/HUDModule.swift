import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Volume and brightness shown in the island instead of the system pop-up.
@MainActor
@Observable
public final class HUDModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.hud",
        name: "Volume & Brightness",
        summary: "Shows volume and brightness beside the notch instead of the macOS pop-up.",
        symbolName: "speaker.wave.2.fill",
        surfaces: [.compact],
        permissions: [PermissionRequirement(.accessibility, reason: "Needed to catch the volume and brightness keys before macOS does.")],
        services: [HUDService.key.name],
        defaultPriority: .high,
        usesPrivateAPI: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { HUDModule() }
    }

    /// In tenths of a second.
    static let shownFor = NumberSetting("hud.shownFor", 14)

    public struct NeedsAccessibility: Error {}

    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: HUDService?
    @ObservationIgnored private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(HUDService.key), service.isRunning else { throw NeedsAccessibility() }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.show($0) }
    }

    public func deactivate() async {
        if let subscription { service?.changes.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
    }

    private func show(_ change: HUDService.Change) {
        let symbol: String, level: Double, name: String
        switch change {
        case .volume(let v, let muted):
            level = muted ? 0 : v
            symbol = level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
            name = "Volume"
        case .brightness(let v):
            level = v
            symbol = v < 0.5 ? "sun.min.fill" : "sun.max.fill"
            name = "Brightness"
        }
        // One key for both, so a new press replaces what's showing.
        context?.publish(
            key: "level",
            content: ActivityContent(leading: .symbol(symbol), trailing: .level(level), accessibilityLabel: "\(name) \(Int((level * 100).rounded())) percent"),
            lifetime: .transient(seconds: Double(Self.shownFor.value) / 10)
        )
    }
}
