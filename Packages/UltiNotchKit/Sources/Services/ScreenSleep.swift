import AppKit

/// Says when the screens go dark and when they come back, for work nobody can see meanwhile.
/// May say twice that they're back.
@MainActor
public final class ScreenSleep {
    private var tokens: [any NSObjectProtocol] = []

    public init(_ action: @escaping @MainActor (_ isAsleep: Bool) -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        // The Mac waking counts too: missing the one message would leave the work stopped for good.
        tokens = [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                  (NSWorkspace.didWakeNotification, false)].map { name, isAsleep in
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
