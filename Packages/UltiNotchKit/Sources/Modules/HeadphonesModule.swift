import NotchModuleKit
import Observation
import Services
import SwiftUI

/// A short hello when Bluetooth headphones connect, with their battery.
@MainActor
public final class HeadphonesModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.headphones",
        name: "Headphones",
        summary: "Shows AirPods and other Bluetooth headphones when they connect\(Edition.isAppStore ? "" : ", with their battery").",
        symbolName: "airpodspro",
        surfaces: [.compact],
        services: [HeadphonesService.key.name],
        defaultPriority: .high,
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { HeadphonesModule() }
    }

    private var context: ModuleContext?
    private var service: HeadphonesService?
    private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(HeadphonesService.key) else { return }
        self.service = service
        subscription = service.connected.subscribe { [weak self] in
            self?.context?.publish(key: "connected", content: Self.content(for: $0), lifetime: .transient(seconds: 4), requestsPeek: true)
        }
    }

    public func deactivate() async {
        if let subscription { service?.connected.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
    }

    static func content(for headphones: HeadphonesService.Headphones) -> ActivityContent {
        let percent = headphones.battery.map { "\(Int(($0 * 100).rounded()))%" }
        let low = (headphones.battery ?? 1) <= 0.2
        return ActivityContent(
            leading: .symbol(symbol(for: headphones.name)),
            trailing: percent.map { .text($0, tint: low ? .critical : .positive) } ?? .symbol("checkmark", tint: .positive),
            accessibilityLabel: "\(headphones.name) connected" + (percent.map { ", battery \($0)" } ?? ""),
            headline: headphones.name
        )
    }

    static func symbol(for name: String) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("speaker") || name.contains("soundlink") || name.contains("homepod") { return "hifispeaker.fill" }
        return "headphones"
    }
}
