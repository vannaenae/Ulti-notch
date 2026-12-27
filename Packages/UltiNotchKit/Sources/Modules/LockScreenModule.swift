import AppKit
import NotchModuleKit
import Services

/// Music, and lyrics if they're on, on the lock screen. Experimental: see LockScreenWindow.
@MainActor
public final class LockScreenModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.lockscreen",
        name: "Lock Screen Player",
        summary: "Experimental. Shows what's playing on the lock screen. Uses an unofficial method that a macOS update could break.",
        symbolName: "lock.fill"
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { LockScreenModule() }
    }

    public struct Unavailable: Error {}

    /// The running Now Playing module, supplied by the app.
    public var media: (@MainActor () -> MediaModule?)?
    private var window: LockScreenWindow?
    private var tokens: [NSObjectProtocol] = []
    private var displayObserver: (any NSObjectProtocol)?
    private var screens: ScreenSleep?
    private var isLocked = false { didSet { update() } }
    /// Lyrics would scroll all night on a screen that's off.
    private var isDark = false { didSet { update() } }

    public init() {}

    public func activate(context: ModuleContext) async throws {
        guard let window = LockScreenWindow() else { throw Unavailable() }
        self.window = window
        let center = DistributedNotificationCenter.default()
        tokens = [
            center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isLocked = true }
            },
            center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isLocked = false }
            },
        ]
        // Another display plugged in, or the lid closed: the card has a new middle to be in.
        displayObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        screens = ScreenSleep { [weak self] in self?.isDark = $0 }
    }

    public func deactivate() async {
        for token in tokens { DistributedNotificationCenter.default().removeObserver(token) }
        tokens = []
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        displayObserver = nil
        screens?.stop()
        screens = nil
        window?.hide()
        window = nil
    }

    private func update() {
        if isLocked, !isDark { show() } else { window?.hide() }
    }

    /// Also when nothing plays: the card is empty then, and fills if music starts while locked.
    public func show() {
        guard let media = media?() else { return }
        window?.show(LockScreenCard(module: media), size: LockScreenCard.size)
    }
}
