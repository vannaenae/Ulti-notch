@_exported import NotchCore
import SwiftUI

/// The full module protocol: lifecycle (from NotchCore) plus SwiftUI surfaces.
///
/// Rules every module follows:
/// - Talk to the system only through services acquired from `ModuleContext`.
/// - Do nothing in `init`. Real work starts in `activate`, so a constructed but
///   inactive module costs nothing.
/// - Views read state the module already holds. No polling inside views. Use
///   `TimelineView` only for content that is on screen.
///
/// Views are type-erased with `AnyView` so the host can hold modules of different
/// types. That costs nothing that matters at one view per module per surface.
@MainActor
public protocol NotchModule: ModuleLifecycle {
    /// Custom compact content for one of this module's activities. Return nil to let the
    /// host render the activity's declarative `ActivityContent` (the default).
    func compactView(for activity: LiveActivity, side: CompactSide) -> AnyView?

    /// Content for the expanded island.
    func expandedView() -> AnyView?

    /// Run a command from the descriptor's `commands`. Only called while active; the
    /// palette enables the module first if needed.
    func perform(command id: String) async
}

public enum CompactSide: String, Hashable, Sendable {
    case leading, trailing
}

public extension NotchModule {
    func compactView(for activity: LiveActivity, side: CompactSide) -> AnyView? { nil }
    func expandedView() -> AnyView? { nil }
    func perform(command id: String) async {}
}
