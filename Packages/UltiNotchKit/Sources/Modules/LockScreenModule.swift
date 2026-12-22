import AppKit
import NotchModuleKit
import Services

/// Music, and lyrics if they're on, on the lock screen. Experimental: see LockScreenWindow.
@MainActor
public final class LockScreenModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.lockscreen",
        name: "Lock Screen Player (experimental)",
        summary: "Shows what's playing on the lock screen. Uses an unofficial method that a macOS update could break.",
        symbolName: "lock.fill",
        surfaces: [.lockScreen],
        usesPrivateAPI: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { LockScreenModule() }
    }

    public struct Unavailable: Error {}

    /// The running Now Playing module, supplied by the app.
    public var media: (@MainActor () -> MediaModule?)?
    private var window: LockScreenWindow?
    private var tokens: [NSObjectProtocol] = []

    public init() {}

    public func activate(context: ModuleContext) async throws {
        guard let window = LockScreenWindow() else { throw Unavailable() }
        self.window = window
        let center = DistributedNotificationCenter.default()
        tokens = [
            center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.show() }
            },
            center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.window?.hide() }
            },
        ]
    }

    public func deactivate() async {
        for token in tokens { DistributedNotificationCenter.default().removeObserver(token) }
        tokens = []
        window?.hide()
        window = nil
    }

    public func show() {
        guard let media = media?(), media.track != nil else { return }
        window?.show(LockScreenCard(module: media), size: LockScreenCard.size(for: media))
    }
}
