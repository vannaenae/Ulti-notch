import Foundation
import NotchModuleKit
import Services

/// Drag a window to the notch, let go on a layout.
@MainActor
public final class WindowSnapModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.snap",
        name: "Window Snap",
        summary: "Drag a window to the notch and drop it on a layout: halves, thirds, quarters or full. Shortcuts work in full screen too.",
        symbolName: "rectangle.split.2x1",
        surfaces: [.expanded],
        commands: [
            CommandDescriptor(id: "left", title: "Move window to the left half", keywords: ["snap", "tile"], symbolName: "rectangle.lefthalf.filled"),
            CommandDescriptor(id: "right", title: "Move window to the right half", keywords: ["snap", "tile"], symbolName: "rectangle.righthalf.filled"),
            CommandDescriptor(id: "full", title: "Make window fill the screen", keywords: ["snap", "maximise", "maximize"], symbolName: "rectangle.fill"),
        ],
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

    public func perform(command id: String) async {
        switch id {
        case "left": service?.snapFrontWindow(to: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        case "right": service?.snapFrontWindow(to: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        case "full": service?.snapFrontWindow(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        default: break
        }
    }

    public func isDraggingWindow() -> Bool { service?.isDraggingWindow() ?? false }
    public func dragWillStart() { service?.reset() }

    public func snap(to frame: CGRect) { service?.snap(to: frame) }
}
