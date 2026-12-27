import Foundation

/// macOS privacy permissions (TCC) and similar consent gates the app may need.
public enum PermissionKind: String, Hashable, Sendable, Codable, CaseIterable {
    /// Event taps that modify or swallow events (HUD replacement), window management.
    case accessibility
    /// Apple Events to a specific app (Music, Spotify). Needs `target`.
    case automation
    case calendars
    case reminders
    case camera
}

/// A permission a module needs, with the user-facing reason shown *before* the system
/// prompt. Requests happen only when the user enables the feature that needs them.
public struct PermissionRequirement: Hashable, Sendable, Codable {
    public var kind: PermissionKind
    /// Bundle identifier for `.automation`, otherwise nil.
    public var target: String?
    /// One plain sentence: what the feature does with this access.
    public var reason: String
    /// False when the module works without it and the permission only adds a capability
    /// (for example, playback controls on top of read-only track info).
    public var isRequired: Bool

    public init(_ kind: PermissionKind, target: String? = nil, reason: String, isRequired: Bool = true) {
        self.kind = kind
        self.target = target
        self.reason = reason
        self.isRequired = isRequired
    }
}
