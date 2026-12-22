import Foundation

/// A saved whole number with a default.
public struct NumberSetting: Sendable {
    public let key: String
    public let standard: Int

    public init(_ key: String, _ standard: Int) {
        self.key = key
        self.standard = standard
    }

    public var value: Int {
        // integer(forKey:) also understands launch arguments, which arrive as text.
        UserDefaults.standard.object(forKey: key) == nil ? standard : UserDefaults.standard.integer(forKey: key)
    }
}

/// Runs an action whenever any setting changes, until it's let go. Actions check their own
/// setting first, because this fires for all of them.
@MainActor
public final class SettingsObserver {
    private nonisolated(unsafe) let token: any NSObjectProtocol

    public init(_ action: @escaping @MainActor () -> Void) {
        token = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            // Next turn of the loop: the change may come from inside the setter that's running now.
            Task { @MainActor in action() }
        }
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}
