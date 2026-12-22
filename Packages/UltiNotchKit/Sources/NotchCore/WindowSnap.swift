import Foundation

/// Window layouts offered when a window is dragged to the notch. Each zone is a fraction
/// of the usable screen, measured from its top-left corner.
public struct SnapLayout: Equatable, Sendable, Identifiable {
    public let id: String
    public let zones: [CGRect]

    private static func grid(_ id: String, _ rows: [[(CGFloat, CGFloat)]]) -> SnapLayout {
        let h = 1 / CGFloat(rows.count)
        return SnapLayout(id: id, zones: rows.enumerated().flatMap { y, row in
            row.map { CGRect(x: $0.0, y: CGFloat(y) * h, width: $0.1, height: h) }
        })
    }

    public static let all: [SnapLayout] = [
        grid("halves", [[(0, 0.5), (0.5, 0.5)]]),
        grid("thirds", [[(0, 1.0 / 3), (1.0 / 3, 1.0 / 3), (2.0 / 3, 1.0 / 3)]]),
        grid("wide", [[(0, 2.0 / 3), (2.0 / 3, 1.0 / 3)]]),
        grid("quarters", [[(0, 0.5), (0.5, 0.5)], [(0, 0.5), (0.5, 0.5)]]),
        grid("full", [[(0, 1)]]),
    ]
}

/// Where the little layout pictures sit inside the open island. The view draws from this and
/// the mouse is tested against it, because a dragged window sends our window no events.
public enum SnapPicker {
    public static let tile = CGSize(width: 74, height: 50)
    static let gap: CGFloat = 12

    /// `area` in any coordinate system whose y grows downwards.
    public static func tileFrame(_ index: Int, in area: CGRect) -> CGRect {
        let count = CGFloat(SnapLayout.all.count)
        let width = count * tile.width + (count - 1) * gap
        return CGRect(x: area.midX - width / 2 + CGFloat(index) * (tile.width + gap), y: area.midY - tile.height / 2,
                      width: tile.width, height: tile.height)
    }

    public static func zoneFrame(_ zone: CGRect, in tile: CGRect) -> CGRect {
        CGRect(x: tile.minX + zone.minX * tile.width, y: tile.minY + zone.minY * tile.height,
               width: zone.width * tile.width, height: zone.height * tile.height)
    }

    public static func zone(at point: CGPoint, in area: CGRect) -> CGRect? {
        for (i, layout) in SnapLayout.all.enumerated() {
            let frame = tileFrame(i, in: area)
            guard frame.insetBy(dx: -gap / 2, dy: -gap).contains(point) else { continue }
            // Clamp, so aiming slightly past an edge still picks the nearest zone.
            let p = CGPoint(x: min(max(point.x, frame.minX), frame.maxX - 0.01), y: min(max(point.y, frame.minY), frame.maxY - 0.01))
            return layout.zones.first { zoneFrame($0, in: frame).contains(p) }
        }
        return nil
    }
}

/// `usable` is AppKit's visibleFrame (y grows upwards); so is the result.
public func snappedFrame(zone: CGRect, usable: CGRect) -> CGRect {
    CGRect(x: usable.minX + zone.minX * usable.width, y: usable.maxY - zone.maxY * usable.height,
           width: zone.width * usable.width, height: zone.height * usable.height).integral
}

/// Tells a window drag from any other drag: while a window is dragged, the pointer keeps the
/// same offset from the window's corner even though it moves.
public struct WindowDragDetector: Sendable {
    private var first: (mouse: CGPoint, window: CGPoint)?
    public init() {}

    public mutating func reset() { first = nil }

    public mutating func isWindowDrag(mouse: CGPoint, windowOrigin: CGPoint) -> Bool {
        guard let first else {
            self.first = (mouse, windowOrigin)
            return false
        }
        let mouseMoved = hypot(mouse.x - first.mouse.x, mouse.y - first.mouse.y)
        let windowMoved = CGPoint(x: windowOrigin.x - first.window.x, y: windowOrigin.y - first.window.y)
        let slip = hypot(windowMoved.x - (mouse.x - first.mouse.x), windowMoved.y - (mouse.y - first.mouse.y))
        // The window trails the pointer by a frame or two, so allow some slip.
        return mouseMoved > 12 && hypot(windowMoved.x, windowMoved.y) > 6 && slip < max(24, mouseMoved * 0.5)
    }
}
