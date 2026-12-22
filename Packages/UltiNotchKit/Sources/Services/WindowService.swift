import AppKit
import NotchCore

/// Finds and moves the window the user is dragging, through Accessibility.
@MainActor
public final class WindowService: ServiceLifecycle {
    public static let key = ServiceKey<WindowService>("windows")
    private var detector = WindowDragDetector()
    private var window: AXUIElement?

    public init() {}
    public func start() {}
    public func stop() { reset() }

    public func reset() {
        detector.reset()
        window = nil
    }

    /// Call as the mouse moves with its button down. True once a window is clearly following it.
    public func isDraggingWindow() -> Bool {
        if window == nil { window = Self.focusedWindow() }
        guard let window, let origin = Self.origin(of: window) else { return false }
        return detector.isWindowDrag(mouse: Self.flip(NSEvent.mouseLocation), windowOrigin: origin)
    }

    /// `frame` in AppKit coordinates. Remembers the window now, because the drag is reset
    /// straight after, and moves it once its app has handled the mouse-up.
    public func snap(to frame: CGRect) {
        guard let window else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            Self.move(window, to: frame)
        }
    }

    /// Moves the frontmost app's window to part of the screen it's on.
    public func snapFrontWindow(to zone: CGRect) {
        guard let window = Self.focusedWindow(), let origin = Self.origin(of: window) else { return }
        // Just inside the corner, so a window that hangs off an edge still finds its screen.
        let corner = Self.flip(CGPoint(x: origin.x + 40, y: origin.y + 10))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(corner) }) ?? NSScreen.main else { return }
        Self.move(window, to: snappedFrame(zone: zone, usable: screen.visibleFrame))
    }

    private static func move(_ window: AXUIElement, to frame: CGRect) {
        var origin = flip(CGPoint(x: frame.minX, y: frame.maxY)), size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else { return }
        // Size twice: a window can refuse to grow until it has moved, and some clamp on moving.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
    }

    /// AppKit measures from the bottom of the main screen, Accessibility from its top.
    private static func flip(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
    }

    private static func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // A hung app must not hang the island.
        AXUIElementSetMessagingTimeout(element, 0.15)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let window = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(window, 0.15)
        return window
    }

    private static func origin(of window: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgPoint, &point) ? point : nil
    }
}
