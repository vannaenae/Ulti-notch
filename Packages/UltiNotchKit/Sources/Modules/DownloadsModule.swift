import NotchModuleKit
import Observation
import Services
import SwiftUI

/// A ring beside the notch while something downloads, and the file's name when it's done.
@MainActor
public final class DownloadsModule: NotchModule {
    // ponytail: off until checked on a real Mac that following Downloads never brings up a permission prompt.
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.downloads",
        name: "Downloads",
        summary: "Shows how far a download is, and tells you when it's done.",
        symbolName: "arrow.down.circle.fill",
        surfaces: [.compact],
        services: [DownloadService.key.name]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { DownloadsModule() }
    }

    private var context: ModuleContext?
    private var service: DownloadService?
    private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(DownloadService.key) else { return }
        self.service = service
        subscription = service.events.subscribe { [weak self] in self?.show($0) }
    }

    public func deactivate() async {
        if let subscription { service?.events.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
    }

    private func show(_ event: DownloadService.Event) {
        switch event {
        case .running(_, nil):
            context?.withdraw(key: "running")
        case .running(let count, let fraction?):
            // Whole percents, so the island isn't redrawn for changes nobody can see.
            let percent = Int(fraction * 100)
            context?.publish(key: "running", content: ActivityContent(
                leading: .symbol("arrow.down.circle.fill"), trailing: .progress(Double(percent) / 100),
                accessibilityLabel: "\(count == 1 ? "Downloading" : "\(count) downloads"), \(percent) percent"))
        case .finished(let name):
            context?.publish(key: "finished", content: ActivityContent(
                leading: .symbol("arrow.down.circle.fill"), trailing: .symbol("checkmark", tint: .positive),
                accessibilityLabel: "\(name) downloaded", headline: name),
                priority: .high, lifetime: .transient(seconds: 4), requestsPeek: true)
        }
    }
}
