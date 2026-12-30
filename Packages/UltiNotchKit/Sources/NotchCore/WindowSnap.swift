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

/// Where the tiles for a dragged file sit in the open island. The view draws from this. macOS can hand a drop on
/// a tile to the island around it, and then this says which tile it was.
public enum DropTiles {
    public static let gap: CGFloat = 8
    public static let top: CGFloat = 6, side: CGFloat = 16, bottom: CGFloat = 14

    /// `area` is the island below its header, `point` in the same coordinates, both with y growing downwards.
    /// Nil between the tiles and around them.
    public static func index(at point: CGPoint, in area: CGRect, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let row = CGRect(x: area.minX + side, y: area.minY + top, width: area.width - 2 * side, height: area.height - top - bottom)
        guard row.contains(point) else { return nil }
        let width = (row.width - CGFloat(count - 1) * gap) / CGFloat(count)
        let place = Int((point.x - row.minX) / (width + gap))
        return point.x - row.minX - CGFloat(place) * (width + gap) <= width ? min(place, count - 1) : nil
    }
}

/// `usable` is AppKit's visibleFrame (y grows upwards); so is the result.
public func snappedFrame(zone: CGRect, usable: CGRect) -> CGRect {
    CGRect(x: usable.minX + zone.minX * usable.width, y: usable.maxY - zone.maxY * usable.height,
           width: zone.width * usable.width, height: zone.height * usable.height).integral
}

/// How often a snapped window is looked at again. Slow apps ignore the first request, and macOS's
/// own tiling can move a window just after we did, so once isn't enough. But it always ends, and a
/// window that has settled somewhere else has its reasons.
public struct SnapTries: Sendable {
    /// Seconds before each look, after the first.
    public static let waits = [0.1, 0.2, 0.3, 0.5]
    private var looks = 0
    /// Where the window ended up last time.
    private var settled: CGRect?
    public init() {}

    /// `wanted` and `now` in the same coordinates.
    public mutating func shouldMove(now: CGRect, wanted: CGRect) -> Bool {
        looks += 1
        guard looks <= Self.waits.count + 1, !Self.isClose(now, wanted) else { return false }
        return looks <= 3 || settled.map { !Self.isClose(now, $0) } ?? true
    }

    public mutating func moved(to frame: CGRect?) { settled = frame }

    public static func isClose(_ a: CGRect, _ b: CGRect) -> Bool { distance(a, b) <= 3 }
    public static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        [a.minX - b.minX, a.minY - b.minY, a.width - b.width, a.height - b.height].map(abs).max() ?? 0
    }
}

/// Some windows have a smallest size bigger than the zone. Keep those on the screen instead of
/// letting them hang off its edge. Same coordinates as `snappedFrame`.
public func fittedOrigin(size: CGSize, zone: CGRect, usable: CGRect) -> CGPoint {
    CGPoint(x: max(usable.minX, min(zone.minX, usable.maxX - size.width)),
            // From the zone's top edge, but never below the bottom of the screen.
            y: min(usable.maxY - size.height, max(zone.maxY - size.height, usable.minY)))
}

/// Tells a window drag from any other drag: while a window is dragged, the pointer keeps the
/// same offset from the window's corner even though it moves. Watch from the start of the drag:
/// at the top of the screen the window stops at the menu bar and no longer follows.
public struct WindowDragDetector: Sendable {
    private var first: (mouse: CGPoint, window: CGRect)?
    /// Once it's a window drag, it stays one until the button is let go.
    public private(set) var isConfirmed = false
    public init() {}

    public mutating func reset() { self = WindowDragDetector() }

    /// Both measured from the top-left of the main screen.
    public mutating func isWindowDrag(mouse: CGPoint, window: CGRect) -> Bool {
        if isConfirmed { return true }
        // A new size means its edge is being dragged, or macOS gave a tiled window its old size
        // back as it was picked up. Start again from here: only the second goes on to follow.
        guard let first, first.window.size == window.size else {
            self.first = (mouse, window)
            return false
        }
        let mouseMoved = hypot(mouse.x - first.mouse.x, mouse.y - first.mouse.y)
        let windowMoved = CGPoint(x: window.minX - first.window.minX, y: window.minY - first.window.minY)
        let slip = hypot(windowMoved.x - (mouse.x - first.mouse.x), windowMoved.y - (mouse.y - first.mouse.y))
        // The window trails the pointer by a frame or two, so allow some slip.
        isConfirmed = mouseMoved > 12 && hypot(windowMoved.x, windowMoved.y) > 6 && slip < max(24, mouseMoved * 0.5)
        return isConfirmed
    }
}
