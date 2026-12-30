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
        /// The player's own volume, 0...100, not the Mac's.
        public var volume: Int?
    }

    /// The ones that are open, the only ones worth switching to.
    @MainActor public static var running: [Player] {
        Player.allCases.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty }
    }

    /// Nil when the player isn't running or isn't allowed.
    public func state(of player: Player, askFirst: Bool = false) -> State? {
        guard isAllowed(player, askFirst: askFirst) else { return nil }
        let id = player == .spotify ? "(id of current track)" : "\"\""
        guard let text = run(player, "return (\(player.shuffle) as text) & linefeed & \(id)") else { return nil }
        var state = Self.parse(text)
        // On its own: if the App Store's sandbox refuses it, only the volume control goes, and shuffle stays.
        state.volume = run(player, "return (sound volume as text)").flatMap { Int($0) }
        return state
    }

    /// Returns what the player says afterwards, which is not always what was asked.
    public func toggleShuffle(_ player: Player) -> State? {
        guard isAllowed(player, askFirst: true) else { return nil }
        _ = run(player, "set \(player.shuffle) to not \(player.shuffle)")
        return state(of: player)
    }

    /// False when the player isn't running or isn't allowed.
    public func setVolume(_ volume: Int, of player: Player) -> Bool {
        guard isAllowed(player, askFirst: true) else { return false }
        return ask(player, "set sound volume to \(min(100, max(0, volume)))") != nil
    }

    /// Pauses the others and plays this one. False when it isn't allowed.
    public func play(_ player: Player) -> Bool {
        guard isAllowed(player, askFirst: true) else { return false }
        for other in Player.allCases where other != player && isAllowed(other, askFirst: false) { _ = ask(other, "pause") }
        return ask(player, "play") != nil
    }

    public struct Details: Sendable {
        public var position: Double?
        public var artwork: Data?
    }

    /// Nil when the player isn't running or isn't allowed. Never asks for permission.
    func details(of player: Player, artwork: Bool) async -> Details? {
        guard isAllowed(player, askFirst: false) else { return nil }
        var details = Details(position: ask(player, "get player position")?.doubleValue)
        guard artwork else { return details }
        switch player {
        case .music: details.artwork = ask(player, "get raw data of artwork 1 of current track")?.data
        case .spotify:
            if let text = run(player, "get artwork url of current track"), let url = URL(string: text), url.scheme == "https" {
                details.artwork = try? await URLSession.shared.data(from: url).0
            }
        }
        return details
    }

    static func parse(_ text: String) -> State {
        let parts = text.split(whereSeparator: \.isNewline).map(String.init)
        return State(isShuffling: parts.first == "true", spotifyTrack: parts.dropFirst().first { $0.hasPrefix("spotify:track:") })
    }

    /// The user said no to this player before, and macOS won't ask again. -1743 is errAEEventNotPermitted.
    public func wasRefused(_ player: Player) -> Bool { permission(player, askFirst: false) == -1743 }

    private func isAllowed(_ player: Player, askFirst: Bool) -> Bool { permission(player, askFirst: askFirst) == noErr }

    /// Nil when the player isn't running.
    private func permission(_ player: Player, askFirst: Bool) -> OSStatus? {
        // Talking to a player that isn't running would open it.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty else { return nil }
        let target = NSAppleEventDescriptor(bundleIdentifier: player.rawValue)
        guard let address = target.aeDesc else { return nil }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, askFirst)
    }

    private func run(_ player: Player, _ command: String) -> String? {
        ask(player, command).map { $0.stringValue ?? "" }
    }

    private func ask(_ player: Player, _ command: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: "tell application id \"\(player.rawValue)\" to \(command)")?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
