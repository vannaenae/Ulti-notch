import Foundation
import NotchModuleKit
import Services

/// Drag a window to the notch, let go on a layout.
@MainActor
public final class WindowSnapModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.snap",
        name: "Window Snap",
        summary: "Drag a window to the notch and drop it on a layout: halves, thirds, quarters or full.",
        symbolName: "rectangle.split.2x1",
        surfaces: [.expanded],
        permissions: [PermissionRequirement(.accessibility, reason: "Needed to move and resize the window you drag.")],
        services: [WindowService.key.name]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { WindowSnapModule() }
    }

    private var service: WindowService?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        guard HUDService.isTrusted else { throw HUDModule.NeedsAccessibility() }
        service = context.acquire(WindowService.key)
    }

    public func deactivate() async { service = nil }

    public func isDraggingWindow() -> Bool { service?.isDraggingWindow() ?? false }
    public func dragEnded() { service?.reset() }

    public func snap(to frame: CGRect) {
        guard let service else { return }
        // The app being dragged still has to handle this mouse-up; move the window after it.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            service.snap(to: frame)
        }
    }
}
