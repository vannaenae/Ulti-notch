import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Calm by default: says nothing while the battery is fine. Speaks on plug/unplug
/// (3 s) and stays visible only while low and unplugged.
@MainActor
@Observable
public final class BatteryModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.battery",
        name: "Battery",
        summary: "Shows charging and low battery around the notch.",
        symbolName: "battery.100percent.bolt",
        surfaces: [.compact],
        services: [PowerService.key.name],
        defaultPriority: .low,
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { BatteryModule() }
    }

    /// Percent at which the warning appears.
    static let low = NumberSetting("battery.lowPercent", 20)
    @ObservationIgnored private var usedLow = 0
    @ObservationIgnored private var settings: SettingsObserver?

    public private(set) var snapshot: PowerService.Snapshot?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: PowerService?
    @ObservationIgnored private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(PowerService.key) else { return }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.snapshot)
        settings = SettingsObserver { [weak self] in
            if let self, let snapshot, usedLow != Self.low.value { update(snapshot) }
        }
    }

    public func deactivate() async {
        settings = nil
        if let subscription { service?.changes.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
    }

    private func update(_ new: PowerService.Snapshot) {
        let old = snapshot
        snapshot = new
        usedLow = Self.low.value
        guard let context, new.hasBattery else { return }
        let pct = new.percentText

        if let old, old.isPluggedIn != new.isPluggedIn {
            context.publish(
                key: "plug",
                content: ActivityContent(
                    leading: .symbol(new.isPluggedIn ? "bolt.fill" : "battery.75percent", tint: new.isPluggedIn ? .positive : .primary),
                    trailing: .text(pct),
                    accessibilityLabel: new.isPluggedIn ? "Plugged in, \(pct)" : "On battery, \(pct)"
                ),
                priority: .normal,
                lifetime: .transient(seconds: 3),
                requestsPeek: true
            )
        }

        if !new.isPluggedIn && new.level * 100 <= Double(usedLow) {
            context.publish(
                key: "low",
                content: ActivityContent(
                    leading: .symbol("battery.25percent", tint: .critical),
                    trailing: .text(pct, tint: .critical),
                    accessibilityLabel: "Low battery, \(pct)"
                )
            )
        } else {
            context.withdraw(key: "low")
        }
    }

    /// Shown in the open island's header.
    public func headerView() -> AnyView { AnyView(BatteryBadge(module: self)) }
}

struct BatteryBadge: View {
    let module: BatteryModule

    var body: some View {
        if let s = module.snapshot, s.hasBattery {
            HStack(spacing: 5) {
                Text(s.percentText).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3.5).strokeBorder(.white.opacity(0.4), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(s.isPluggedIn ? Color.green : s.level * 100 <= Double(BatteryModule.low.value) ? Color.red : Color.white)
                        .frame(width: max(2, 19 * s.level))
                        .padding(2)
                }
                .frame(width: 23, height: 11)
                if s.isPluggedIn { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Battery \(s.percentText)\(s.isPluggedIn ? ", plugged in" : "")")
        }
    }
}
