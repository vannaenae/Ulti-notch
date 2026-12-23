import AppKit

/// What Music and Spotify only tell to apps that ask them directly. macOS asks the user once
/// per player, and only `askFirst` can bring that question up.
public actor PlayerScript {
    public static let shared = PlayerScript()

    public enum Player: String, Sendable, CaseIterable {
        case spotify = "com.spotify.client"
        case music = "com.apple.Music"

        public var name: String { self == .spotify ? "Spotify" : "Music" }
        var shuffle: String { self == .spotify ? "shuffling" : "shuffle enabled" }
    }

    public struct State: Equatable, Sendable {
        public var isShuffling: Bool
        /// "spotify:track:…". Nil for Music, local files and ads.
        public var spotifyTrack: String?
    }

    /// Nil when the player isn't running or isn't allowed.
    public func state(of player: Player, askFirst: Bool = false) -> State? {
        guard isAllowed(player, askFirst: askFirst) else { return nil }
        let id = player == .spotify ? "(id of current track)" : "\"\""
        guard let text = run(player, "return (\(player.shuffle) as text) & linefeed & \(id)") else { return nil }
        return Self.parse(text)
    }

    /// Returns what the player says afterwards, which is not always what was asked.
    public func toggleShuffle(_ player: Player) -> State? {
        guard isAllowed(player, askFirst: true) else { return nil }
        _ = run(player, "set \(player.shuffle) to not \(player.shuffle)")
        return state(of: player)
    }

    static func parse(_ text: String) -> State {
        let parts = text.split(whereSeparator: \.isNewline).map(String.init)
        return State(isShuffling: parts.first == "true", spotifyTrack: parts.dropFirst().first { $0.hasPrefix("spotify:track:") })
    }

    private func isAllowed(_ player: Player, askFirst: Bool) -> Bool {
        // Talking to a player that isn't running would open it.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty else { return false }
        let target = NSAppleEventDescriptor(bundleIdentifier: player.rawValue)
        guard let address = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, askFirst) == noErr
    }

    private func run(_ player: Player, _ command: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: "tell application id \"\(player.rawValue)\" to \(command)")?.executeAndReturnError(&error)
        return error == nil ? result?.stringValue ?? "" : nil
    }
}
