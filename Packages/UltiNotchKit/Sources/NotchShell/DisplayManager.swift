import AppKit
import NotchModuleKit

/// Keeps one island per chosen display. Rebuilt on display changes and on wake, and made
/// small or hidden while a full-screen app covers that display.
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
        // Nobody can see it then, and an open page would keep the camera and its other work going.
        let collapse: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.collapse() } }
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: rebuild),
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: rebuild),
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: recheck),
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: recheck),
            workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: collapse),
            workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main, using: collapse),
            DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: collapse),
        ]
        self.rebuild()
    }

    public func resolutionChanged() { islands.values.forEach { $0.resolutionChanged() } }

    public func preferencesChanged() {
        islands.values.forEach { $0.preferencesChanged() }
        rebuild()
    }

    public func open(page: ModuleID? = nil) { islandAtPointer?.open(page: page) }

    /// `types`: the page has a field, and the cursor goes there.
    public func toggle(page: ModuleID, types: Bool = false) { islandAtPointer?.toggle(page: page, types: types) }
    public func togglePalette() { islandAtPointer?.togglePalette() }

    private func collapse() { islands.values.forEach { $0.collapse() } }

    /// Where the user is working, or any island if that screen has none.
    private var islandAtPointer: IslandController? {
        // Typing in one, wherever the pointer went: a second shortcut is for that one.
        if let typing = islands.values.first(where: { $0.hasKeyboard }) { return typing }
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
        let spaces = FullScreenSpaces.displays()
        // Bounds and layers need no Screen Recording permission; only window names would.
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = raw.compactMap { info -> WindowInfo? in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return WindowInfo(layer: layer, frame: frame)
        }
        for screen in NSScreen.screens {
            let id = screen.displayID
            // Window sizes catch apps that fill the screen without a Space of their own. When displays share
            // Spaces only the main one has a menu bar, so on the others a maximised window looks the same.
            // The App Store edition has nothing else to go by.
            let hasMenuBar = NSScreen.screensHaveSeparateSpaces || id == NSScreen.screens.first?.displayID
            islands[id]?.setFullScreen(spaces.contains(id)
                || (hasMenuBar || Edition.isAppStore) && isFullScreen(windows: windows, screen: CGDisplayBounds(id), topInset: screen.safeAreaInsets.top))
        }
    }
}

/// Which displays are showing a full-screen Space. Private API: empty if macOS stops answering.
@MainActor
private enum FullScreenSpaces {
    #if APP_STORE
    static func displays() -> Set<CGDirectDisplayID> { [] }
    #else
    private typealias Connect = @convention(c) () -> Int32
    private typealias Copy = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let connect = library.flatMap { dlsym($0, "SLSMainConnectionID") }.map { unsafeBitCast($0, to: Connect.self) }
    private static let copy = library.flatMap { dlsym($0, "SLSCopyManagedDisplaySpaces") }.map { unsafeBitCast($0, to: Copy.self) }

    static func displays() -> Set<CGDirectDisplayID> {
        guard let connect, let copy, let all = copy(connect())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        let names = Set(all.filter { (($0["Current Space"] as? [String: Any])?["type"] as? Int) == 4 }.compactMap { $0["Display Identifier"] as? String })
        return Set(NSScreen.screens.map(\.displayID).filter { id in
            // "Main" stands for every display when they share Spaces.
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return names.contains("Main") }
            return names.contains("Main") || names.contains(CFUUIDCreateString(nil, uuid) as String)
        })
    }
    #endif
}
