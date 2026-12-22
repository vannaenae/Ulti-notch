import AppKit
import NotchModuleKit

/// Keeps one island per chosen display. Rebuilt on display changes and on wake, hidden
/// while a full-screen app covers that display.
@MainActor
public final class DisplayManager {
    private let content: IslandContent
    private let preferences: IslandPreferences
    // ponytail: keyed by CGDirectDisplayID (stable per session). Switch to display UUIDs
    // when per-display settings are persisted.
    private var islands: [CGDirectDisplayID: IslandController] = [:]
    private var observers: [NSObjectProtocol] = []
    private var suppressionCheck: Task<Void, Never>?

    public init(content: IslandContent, preferences: IslandPreferences) {
        self.content = content
        self.preferences = preferences
        let rebuild: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.rebuild() } }
        let recheck: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.scheduleSuppressionCheck() } }
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: rebuild),
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: rebuild),
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: recheck),
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: recheck),
        ]
        self.rebuild()
    }

    public func resolutionChanged() { islands.values.forEach { $0.resolutionChanged() } }

    public func preferencesChanged() {
        islands.values.forEach { $0.preferencesChanged() }
        rebuild()
    }

    public func open(page: ModuleID? = nil) { islandAtPointer?.open(page: page) }

    public func toggle(page: ModuleID) { islandAtPointer?.toggle(page: page) }
    public func togglePalette() { islandAtPointer?.togglePalette() }

    /// Where the user is working, or any island if that screen has none.
    private var islandAtPointer: IslandController? {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        return screen.flatMap { islands[$0.displayID] } ?? islands.values.first
    }

    private func rebuild() {
        var screens = NSScreen.screens
        if preferences.displays == .builtIn {
            let builtIn = screens.filter { CGDisplayIsBuiltin($0.displayID) != 0 }
            // Lid closed: fall back to the main display instead of vanishing.
            screens = builtIn.isEmpty ? Array(screens.prefix(1)) : builtIn
        }
        var seen = Set<CGDirectDisplayID>()
        for screen in screens {
            let id = screen.displayID
            seen.insert(id)
            if let island = islands[id] {
                island.update(screen: screen)
            } else {
                islands[id] = IslandController(screen: screen, content: content, preferences: preferences) { [weak self] in self?.scheduleSuppressionCheck() }
            }
        }
        for (id, island) in islands where !seen.contains(id) {
            island.close()
            islands[id] = nil
        }
        scheduleSuppressionCheck()
    }

    /// The window list settles shortly after the Space animation, so look twice.
    private func scheduleSuppressionCheck() {
        suppressionCheck?.cancel()
        suppressionCheck = Task { [weak self] in
            for delay in [0.1, 0.7] {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.checkSuppression()
            }
        }
    }

    private func checkSuppression() {
        guard preferences.hidesInFullScreen else { return islands.values.forEach { $0.setSuppressed(false) } }
        // Bounds and layers need no Screen Recording permission; only window names would.
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = raw.compactMap { info -> WindowInfo? in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return WindowInfo(layer: layer, frame: frame)
        }
        for screen in NSScreen.screens {
            islands[screen.displayID]?.setSuppressed(
                isFullScreen(windows: windows, screen: CGDisplayBounds(screen.displayID), topInset: screen.safeAreaInsets.top))
        }
    }
}
