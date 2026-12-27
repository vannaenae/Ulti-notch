import AppKit

/// Says when the screens go dark and when they come back, for work nobody can see meanwhile.
@MainActor
public final class ScreenSleep {
    private var tokens: [any NSObjectProtocol] = []

    public init(_ action: @escaping @MainActor (_ isAsleep: Bool) -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        tokens = [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)].map { name, isAsleep in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { action(isAsleep) }
            }
        }
    }

    public func stop() {
        for token in tokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        tokens = []
    }
}
