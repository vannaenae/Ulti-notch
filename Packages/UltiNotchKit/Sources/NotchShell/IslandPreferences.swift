import Foundation
import NotchModuleKit
import Observation
import SwiftUI

/// User choices for the island. Every change applies live and is saved at once.
@MainActor
@Observable
public final class IslandPreferences {
    public enum Style: String, CaseIterable, Sendable { case black, glass }
    public enum Displays: String, CaseIterable, Sendable { case all, builtIn }
    /// Of the open notch. Closed, it has to match the real one.
    public enum Corners: String, CaseIterable, Sendable {
        case crisp, soft, round
        var radius: CGFloat { switch self { case .crisp: 12; case .soft: 22; case .round: 30 } }
    }
    public enum Motion: String, CaseIterable, Sendable {
        case calm, standard, lively
        /// macOS's Reduce Motion wins over any of them.
        func animation(opening: Bool, reduced: Bool) -> Animation {
            if reduced { return .easeOut(duration: 0.15) }
            // Opening has a little life; closing is quick and settles without wobble.
            return switch self {
            case .calm: .smooth(duration: opening ? 0.4 : 0.34)
            case .standard: opening ? .spring(duration: 0.34, bounce: 0.18) : .spring(duration: 0.34, bounce: 0.06)
            case .lively: opening ? .spring(duration: 0.38, bounce: 0.34) : .spring(duration: 0.34, bounce: 0.12)
            }
        }
    }

    public var style: Style { didSet { defaults.set(style.rawValue, forKey: "island.style"); onChange?() } }
    public var background: IslandBackground { didSet { defaults.set(background.rawValue, forKey: "island.background") } }
    public var corners: Corners { didSet { defaults.set(corners.rawValue, forKey: "island.corners") } }
    public var motion: Motion { didSet { defaults.set(motion.rawValue, forKey: "island.motion") } }
    /// The open notch's size, 1 being the size it was designed at.
    public var size: Double { didSet { defaults.set(size, forKey: "island.size"); onChange?() } }
    /// Smaller than this and the icons run under the camera; bigger and they outgrow its height.
    public static let sizes = 0.85...1.5
    public var displays: Displays { didSet { defaults.set(displays.rawValue, forKey: "island.displays"); onChange?() } }
    public var expandsOnHover: Bool { didSet { defaults.set(expandsOnHover, forKey: "island.expandsOnHover"); onChange?() } }
    public var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: "island.hoverDelay"); onChange?() } }
    public var haptics: Bool { didSet { defaults.set(haptics, forKey: "island.haptics"); onChange?() } }
    public var hidesInFullScreen: Bool { didSet { defaults.set(hidesInFullScreen, forKey: "island.hidesInFullScreen"); onChange?() } }
    public var accent: IslandAccent.Choice { didSet { defaults.set(accent.rawValue, forKey: "island.accent"); IslandAccent.shared.choice = accent } }
    /// How long it stays open once the pointer has left.
    public var closeDelay: Double { didSet { defaults.set(closeDelay, forKey: "island.closeDelay"); onChange?() } }
    /// How long a name stays under the notch. 0 never shows one.
    public var announcementTime: Double { didSet { defaults.set(announcementTime, forKey: "island.announcementTime"); onChange?() } }
    public var swipes: Bool { didSet { defaults.set(swipes, forKey: "island.swipes"); onChange?() } }
    /// Opens where it was left, rather than on the first tab.
    public var opensOnLastPage: Bool { didSet { defaults.set(opensOnLastPage, forKey: "island.opensOnLastPage"); onChange?() } }
    /// Page ids. Ones that aren't in it, such as a new feature's, come after in their usual order.
    public var tabOrder: [String] { didSet { defaults.set(tabOrder, forKey: "island.tabOrder"); onTabsChange?() } }
    /// Without a tab, but still there for shortcuts and the command palette.
    public var hiddenTabs: Set<String> { didSet { defaults.set(hiddenTabs.sorted(), forKey: "island.hiddenTabs"); onTabsChange?() } }

    @ObservationIgnored public var onTabsChange: (@MainActor () -> Void)?
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "island.expandsOnHover": true, "island.hoverDelay": 0.08, "island.haptics": true, "island.hidesInFullScreen": false, "island.size": 1.0,
            "island.closeDelay": 0.4, "island.announcementTime": 2.5, "island.swipes": true,
        ])
        style = Style(rawValue: defaults.string(forKey: "island.style") ?? "") ?? .black
        background = IslandBackground(rawValue: defaults.string(forKey: "island.background") ?? "") ?? .black
        corners = Corners(rawValue: defaults.string(forKey: "island.corners") ?? "") ?? .soft
        motion = Motion(rawValue: defaults.string(forKey: "island.motion") ?? "") ?? .standard
        let saved = defaults.double(forKey: "island.size")
        size = min(max(saved, Self.sizes.lowerBound), Self.sizes.upperBound)
        displays = Displays(rawValue: defaults.string(forKey: "island.displays") ?? "") ?? .all
        expandsOnHover = defaults.bool(forKey: "island.expandsOnHover")
        hoverDelay = defaults.double(forKey: "island.hoverDelay")
        haptics = defaults.bool(forKey: "island.haptics")
        hidesInFullScreen = defaults.bool(forKey: "island.hidesInFullScreen")
        accent = IslandAccent.Choice(rawValue: defaults.string(forKey: "island.accent") ?? "") ?? .system
        closeDelay = defaults.double(forKey: "island.closeDelay")
        announcementTime = defaults.double(forKey: "island.announcementTime")
        swipes = defaults.bool(forKey: "island.swipes")
        opensOnLastPage = defaults.bool(forKey: "island.opensOnLastPage")
        tabOrder = defaults.stringArray(forKey: "island.tabOrder") ?? []
        hiddenTabs = Set(defaults.stringArray(forKey: "island.hiddenTabs") ?? [])
        IslandAccent.shared.choice = accent
    }

    /// Everything about how it looks, to tell when any of it changes.
    struct Look: Equatable { var style: Style, background: IslandBackground, corners: Corners, motion: Motion, accent: IslandAccent.Choice }
    var look: Look { Look(style: style, background: background, corners: corners, motion: motion, accent: accent) }
    public var hasUsualLook: Bool { look == Look(style: .black, background: .black, corners: .soft, motion: .standard, accent: .system) && abs(size - 1) < 0.01 }

    public func resetLook() {
        (style, background, corners, motion, accent) = (.black, .black, .soft, .standard, .system)
        if size != 1 { size = 1 }
    }

    /// Puts pages in the user's order and marks the ones without a tab.
    public func arranged(_ pages: [ModulePage]) -> [ModulePage] {
        let places = Dictionary(tabOrder.enumerated().map { ($1, $0) }) { first, _ in first }
        func place(_ index: Int) -> (Int, Int) { (places[pages[index].id.rawValue] ?? Int.max, index) }
        return pages.indices.sorted { place($0) < place($1) }.map { index in
            var page = pages[index]
            page.isHidden = hiddenTabs.contains(page.id.rawValue)
            return page
        }
    }
}
