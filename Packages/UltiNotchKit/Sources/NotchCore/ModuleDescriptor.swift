import Foundation

/// Stable, reverse-DNS identifier for a module, e.g. `app.ultinotch.media`.
///
/// IDs are persisted in settings and exported files, so they must never change
/// once a module has shipped. Third-party modules will use their own reverse-DNS prefix.
public struct ModuleID: RawRepresentable, Hashable, Sendable, Codable, Comparable,
    CustomStringConvertible, ExpressibleByStringLiteral
{
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public var description: String { rawValue }

    public static func < (lhs: ModuleID, rhs: ModuleID) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Lowercase reverse-DNS with at least three components. Kept strict so IDs stay
    /// usable as UserDefaults keys, file names and XPC service names later.
    public var isWellFormed: Bool {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return false }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(allowed.contains) }
    }
}

/// An action the command palette can find and run, e.g. "Start focus timer".
///
/// Declared on the descriptor, not the instance, so the palette can list a disabled
/// module's commands and offer to switch it on: the feature is discoverable by typing
/// even before the user knows it exists.
public struct CommandDescriptor: Hashable, Sendable, Codable, Identifiable {
    /// Unique within the module.
    public let id: String
    public var title: String
    /// Extra words the palette matches on ("caffeinate" finds "Stay awake").
    public var keywords: [String]
    public var symbolName: String

    public init(id: String, title: String, keywords: [String] = [], symbolName: String) {
        self.id = id
        self.title = title
        self.keywords = keywords
        self.symbolName = symbolName
    }
}

/// Everything the host needs to know about a module *without instantiating it*.
///
/// The Settings window, onboarding and permission flow all read descriptors only.
/// A disabled module is never constructed, which is how "disabled modules use zero
/// resources" is enforced structurally rather than by convention.
public struct ModuleDescriptor: Hashable, Sendable, Codable, Identifiable {
    public let id: ModuleID
    public var name: String
    public var summary: String
    /// SF Symbol name used in Settings and onboarding.
    public var symbolName: String
    public var commands: [CommandDescriptor]
    public var permissions: [PermissionRequirement]
    /// Services the module will acquire. Lets Settings explain resource use and lets
    /// the host pre-validate that every service is registered.
    public var services: [String]
    /// Default priority class for this module's live activities.
    public var defaultPriority: ActivityPriority
    public var enabledByDefault: Bool
    /// True if any part of the module talks to the network. Network modules are
    /// always opt-in (see `validationIssues`).
    public var usesNetwork: Bool

    public init(
        id: ModuleID,
        name: String,
        summary: String,
        symbolName: String,
        commands: [CommandDescriptor] = [],
        permissions: [PermissionRequirement] = [],
        services: [String] = [],
        defaultPriority: ActivityPriority = .normal,
        enabledByDefault: Bool = false,
        usesNetwork: Bool = false
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.symbolName = symbolName
        self.commands = commands
        self.permissions = permissions
        self.services = services
        self.defaultPriority = defaultPriority
        self.enabledByDefault = enabledByDefault
        self.usesNetwork = usesNetwork
    }

    /// Product rules that every descriptor must satisfy. Checked in unit tests for
    /// every first-party module and at registration time for everything else.
    public var validationIssues: [ModuleValidationIssue] {
        var issues: [ModuleValidationIssue] = []
        if !id.isWellFormed { issues.append(.malformedID) }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(.missingName) }
        if Set(commands.map(\.id)).count != commands.count { issues.append(.duplicateCommandID) }
        // First launch must need zero permissions.
        if enabledByDefault && permissions.contains(where: \.isRequired) {
            issues.append(.enabledByDefaultButNeedsPermission)
        }
        // User data stays on device unless the user opts in.
        if enabledByDefault && usesNetwork { issues.append(.enabledByDefaultButUsesNetwork) }
        if permissions.contains(where: { $0.reason.trimmingCharacters(in: .whitespaces).isEmpty }) {
            issues.append(.permissionWithoutReason)
        }
        return issues
    }
}

public enum ModuleValidationIssue: String, Hashable, Sendable, Codable {
    case malformedID
    case missingName
    case enabledByDefaultButNeedsPermission
    case enabledByDefaultButUsesNetwork
    case permissionWithoutReason
    case duplicateCommandID
}
