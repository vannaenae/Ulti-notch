import Foundation

/// Hardware media keys the HUD takes over.
public enum HUDKey: Int, Sendable {
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7

    /// Decodes `data1` of a system-defined (subtype 8) event.
    public static func decode(data1: Int) -> (key: HUDKey, isDown: Bool)? {
        guard let key = HUDKey(rawValue: (data1 >> 16) & 0xFFFF) else { return nil }
        return (key, (data1 >> 8) & 0xFF == 0x0A)
    }
}

/// Next level after one key press: sixteen steps like macOS, or quarter steps with
/// Option-Shift. Snaps to the grid so levels never drift.
public func steppedLevel(_ level: Double, up: Bool, fine: Bool) -> Double {
    let steps = fine ? 64.0 : 16.0
    let position = (level * steps).rounded()
    return min(1, max(0, (position + (up ? 1 : -1)) / steps))
}

/// A window as reported by the window server, in global top-left coordinates.
public struct WindowInfo: Equatable, Sendable {
    public var layer: Int
    public var frame: CGRect
    public init(layer: Int, frame: CGRect) {
        self.layer = layer
        self.frame = frame
    }
}

/// True when a full-screen app covers `screen`: an ordinary window spans its full width and
/// reaches the bottom, and the menu bar (layer 24) is gone. A merely maximised window
/// leaves the menu bar in place.
public func isFullScreen(windows: [WindowInfo], screen: CGRect, topInset: CGFloat) -> Bool {
    let menuBarVisible = windows.contains {
        $0.layer == 24 && $0.frame.width >= screen.width - 1 && abs($0.frame.minY - screen.minY) < 2
            && $0.frame.midX > screen.minX && $0.frame.midX < screen.maxX
    }
    guard !menuBarVisible else { return false }
    return windows.contains {
        $0.layer == 0 && abs($0.frame.minX - screen.minX) < 2 && abs($0.frame.width - screen.width) < 2
            && $0.frame.minY <= screen.minY + topInset + 2 && $0.frame.maxY >= screen.maxY - 2
    }
}
