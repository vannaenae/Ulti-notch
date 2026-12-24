import Foundation
import Observation

/// User choices for the island. Every change applies live and is saved at once.
@MainActor
@Observable
public final class IslandPreferences {
    public enum Style: String, CaseIterable, Sendable { case black, glass }
    public enum Displays: String, CaseIterable, Sendable { case all, builtIn }

    public var style: Style { didSet { defaults.set(style.rawValue, forKey: "island.style"); onChange?() } }
    /// The open notch's size, 1 being the size it was designed at.
    public var size: Double { didSet { defaults.set(size, forKey: "island.size"); onChange?() } }
    /// Smaller than this and the icons run under the camera; bigger and they outgrow its height.
    public static let sizes = 0.85...1.5
    public var displays: Displays { didSet { defaults.set(displays.rawValue, forKey: "island.displays"); onChange?() } }
    public var expandsOnHover: Bool { didSet { defaults.set(expandsOnHover, forKey: "island.expandsOnHover"); onChange?() } }
    public var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: "island.hoverDelay"); onChange?() } }
    public var haptics: Bool { didSet { defaults.set(haptics, forKey: "island.haptics"); onChange?() } }
    public var hidesInFullScreen: Bool { didSet { defaults.set(hidesInFullScreen, forKey: "island.hidesInFullScreen"); onChange?() } }

    @ObservationIgnored public var onChange: (@MainActor () -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "island.expandsOnHover": true, "island.hoverDelay": 0.12, "island.haptics": true, "island.hidesInFullScreen": false, "island.size": 1.0,
        ])
        style = Style(rawValue: defaults.string(forKey: "island.style") ?? "") ?? .black
        let saved = defaults.double(forKey: "island.size")
        size = min(max(saved, Self.sizes.lowerBound), Self.sizes.upperBound)
        displays = Displays(rawValue: defaults.string(forKey: "island.displays") ?? "") ?? .all
        expandsOnHover = defaults.bool(forKey: "island.expandsOnHover")
        hoverDelay = defaults.double(forKey: "island.hoverDelay")
        haptics = defaults.bool(forKey: "island.haptics")
        hidesInFullScreen = defaults.bool(forKey: "island.hidesInFullScreen")
    }
}
