import AppKit
import NotchCore

/// Finds the window the user is dragging, and moves windows through Accessibility.
@MainActor
public final class WindowService: ServiceLifecycle {
    public static let key = ServiceKey<WindowService>("windows")
    private var detector = WindowDragDetector()
    private var dragged: (id: CGWindowID, pid: pid_t)?
    private var hasLooked = false
    private var lastLook: TimeInterval = 0
    private var placing: Task<Void, Never>?

    public init() {}
    public func start() {}
    public func stop() {
        reset()
        placing?.cancel()
    }

    /// Call when the mouse button goes down. Not when it comes up: every display's island hears
    /// that, and the first would forget the window before the one it was dropped on could move it.
    public func reset() {
        detector.reset()
        dragged = nil
        hasLooked = false
        lastLook = 0
    }

    /// Call as the mouse moves with its button down. True once a window is clearly following it.
    /// Asks the window server, not the app, so a busy app can't make it miss.
    public func isDraggingWindow() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard !detector.isConfirmed, now - lastLook > 0.03 else { return detector.isConfirmed }
        lastLook = now
        let mouse = Self.flip(NSEvent.mouseLocation)
        if !hasLooked {
            hasLooked = true
            dragged = Self.window(at: mouse)
        }
        guard let dragged, let frame = Self.info(.optionIncludingWindow, dragged.id).first?.frame else { return false }
        return detector.isWindowDrag(mouse: mouse, window: frame)
    }

    /// `frame` in AppKit coordinates. Waits for the app to handle the mouse-up first.
    public func snap(to frame: CGRect) {
        guard let dragged, let window = Self.element(dragged.id, dragged.pid) else { return NSSound.beep() }
        place(window, after: 0.08) {
            guard let screen = Self.screen(showing: frame) else { return nil }
            return (frame, screen.visibleFrame)
        }
    }

    /// Moves the frontmost app's window to part of the screen it's on.
    public func snapFrontWindow(to zone: CGRect) {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              let window = Self.windows(of: app.processIdentifier).first else { return NSSound.beep() }
        place(window, after: 0) {
            // Asked again each time: the usable area is different in full screen.
            guard let frame = Self.frame(of: window), let screen = Self.screen(showing: Self.flip(frame)) else { return nil }
            return (snappedFrame(zone: zone, usable: screen.visibleFrame), screen.visibleFrame)
        }
    }

    // MARK: Moving

    /// Looks again for a second afterwards. Slow apps ignore the first request, and macOS's own
    /// tiling can move a window dropped at the top of the screen after we did.
    private func place(_ window: AXUIElement, after delay: Double, _ target: @escaping @MainActor () -> (zone: CGRect, usable: CGRect)?) {
        placing?.cancel()
        placing = Task {
            guard await Self.leaveFullScreen(window) else { return NSSound.beep() }
            Self.stopAnimating(window)
            var settled: CGRect?
            for (attempt, wait) in [delay, 0.1, 0.2, 0.3, 0.5].enumerated() {
                try? await Task.sleep(for: .seconds(wait))
                // Picked up again: the user's hand wins.
                guard !Task.isCancelled, attempt == 0 || NSEvent.pressedMouseButtons == 0 else { return }
                // No answer means the app is hung or the window is gone.
                guard let now = Self.frame(of: window), let (zone, usable) = target() else { return NSSound.beep() }
                if Self.isClose(now, Self.flip(zone)) || (attempt > 2 && settled.map { Self.isClose(now, $0) } == true) { continue }
                settled = Self.move(window, to: zone, usable: usable)
            }
        }
    }

    /// macOS ignores a new size for a full-screen window, so take it out of full screen first.
    private static func leaveFullScreen(_ window: AXUIElement) async -> Bool {
        func isFullScreen() -> Bool { value(window, "AXFullScreen") as? Bool ?? false }
        guard isFullScreen() else { return true }
        AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanFalse)
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return false }
            if !isFullScreen() {
                // The window is still flying back to its old place.
                try? await Task.sleep(for: .milliseconds(600))
                return true
            }
        }
        return false
    }

    /// Chrome, Electron and others switch this on for assistive apps, and then animate or ignore
    /// a new size. VoiceOver needs it; nothing else does.
    private static func stopAnimating(_ window: AXUIElement) {
        var pid: pid_t = 0
        guard !NSWorkspace.shared.isVoiceOverEnabled, AXUIElementGetPid(window, &pid) == .success else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard value(app, "AXEnhancedUserInterface") as? Bool == true else { return }
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
    }

    /// Returns where it ended up, which is not always where it was sent.
    private static func move(_ window: AXUIElement, to zone: CGRect, usable: CGRect) -> CGRect? {
        // Size twice: a window can refuse to grow until it has moved, and some clamp on moving.
        set(window, size: zone.size)
        set(window, origin: flip(zone).origin)
        set(window, size: zone.size)
        guard let now = frame(of: window) else { return nil }
        guard now.width > zone.width + 2 || now.height > zone.height + 2 else { return now }
        let origin = fittedOrigin(size: now.size, zone: zone, usable: usable)
        set(window, origin: flip(CGRect(origin: origin, size: now.size)).origin)
        return frame(of: window)
    }

    private static func set(_ window: AXUIElement, size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) }
    }

    private static func set(_ window: AXUIElement, origin: CGPoint) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) }
    }

    // MARK: Coordinates

    /// AppKit measures from the bottom of the main screen, Accessibility from its top.
    private static func flip(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
    }

    private static func flip(_ r: CGRect) -> CGRect {
        CGRect(origin: flip(CGPoint(x: r.minX, y: r.maxY)), size: r.size)
    }

    private static func isClose(_ a: CGRect, _ b: CGRect) -> Bool { distance(a, b) <= 3 }

    private static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        [a.minX - b.minX, a.minY - b.minY, a.width - b.width, a.height - b.height].map(abs).max() ?? 0
    }

    /// The screen with most of this on it. `frame` in AppKit coordinates.
    private static func screen(showing frame: CGRect) -> NSScreen? {
        func area(_ screen: NSScreen) -> CGFloat {
            let shared = screen.frame.intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return NSScreen.screens.max { area($0) < area($1) }
    }

    // MARK: Finding windows

    /// Needs no permission: only window names would.
    private static func info(_ options: CGWindowListOption, _ id: CGWindowID = kCGNullWindowID) -> [(id: CGWindowID, pid: pid_t, frame: CGRect)] {
        (CGWindowListCopyWindowInfo(options, id) as? [[String: Any]] ?? []).compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, info[kCGWindowAlpha as String] as? Double != 0,
                  let id = info[kCGWindowNumber as String] as? Int, let pid = info[kCGWindowOwnerPID as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (CGWindowID(id), pid_t(pid), frame)
        }
    }

    /// The frontmost window at a point, whichever app is active: a window can be dragged from the back.
    private static func window(at point: CGPoint) -> (id: CGWindowID, pid: pid_t)? {
        info([.optionOnScreenOnly, .excludeDesktopElements]).first { $0.frame.contains(point) }.map { ($0.id, $0.pid) }
    }

    /// The same window as Accessibility knows it: the one of this app in the same place.
    private static func element(_ id: CGWindowID, _ pid: pid_t) -> AXUIElement? {
        guard let place = info(.optionIncludingWindow, id).first?.frame else { return nil }
        return windows(of: pid).compactMap { window in frame(of: window).map { (window, distance($0, place)) } }
            .min { $0.1 < $1.1 }?.0
    }

    /// An app's windows, the one in use first. Some apps never say which that is.
    private static func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        // A hung app must not hang the island.
        AXUIElementSetMessagingTimeout(app, 0.5)
        let current = [kAXFocusedWindowAttribute, kAXMainWindowAttribute].compactMap { name -> AXUIElement? in
            guard let window = value(app, name), CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
            return unsafeDowncast(window, to: AXUIElement.self)
        }
        let all = current + (value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [])
        for window in all { AXUIElementSetMessagingTimeout(window, 0.5) }
        return all
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// In Accessibility's coordinates.
    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let origin = value(window, kAXPositionAttribute), CFGetTypeID(origin) == AXValueGetTypeID(),
              let size = value(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(unsafeDowncast(origin, to: AXValue.self), .cgPoint, &frame.origin),
              AXValueGetValue(unsafeDowncast(size, to: AXValue.self), .cgSize, &frame.size) else { return nil }
        return frame
    }
}
