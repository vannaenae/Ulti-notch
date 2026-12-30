import AppKit
import NotchModuleKit
import Observation

/// A message of your own, typed out under the notch.
@MainActor
@Observable
public final class TypewriterModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.typewriter",
        name: "Typewriter",
        summary: "Types a message of yours under the notch, letter by letter, when you ask for it.",
        symbolName: "character.cursor.ibeam",
        commands: [CommandDescriptor(id: "show", title: "Type my message", keywords: ["typewriter", "text"], symbolName: "character.cursor.ibeam")]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { TypewriterModule() }
    }

    static let messageKey = "typewriter.message"
    /// Letters a second.
    static let speed = NumberSetting("typewriter.speed", 14)
    static let onWake = NumberSetting("typewriter.onWake", 0)
    static let daily = NumberSetting("typewriter.daily", 0)
    /// Minutes past midnight.
    static let time = NumberSetting("typewriter.time", 540)
    /// One line under the notch, and no more fits.
    static let longest = 40

    /// Why the last one didn't show.
    private(set) var problem: String?
    /// False while something that matters more has the notch. Set by the app.
    @ObservationIgnored public var mayShow: (@MainActor () -> Bool)?
    @ObservationIgnored public var openSettings: (@MainActor () -> Void)?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var settings: SettingsObserver?
    @ObservationIgnored private var tokens: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var scheduled: Int?
    @ObservationIgnored private var hasJustWoken = false

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (TypewriterModule) -> Void) {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }))
        }
        on(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.woke() }
        // Behind the lock screen nobody would see it, so it waits for that to go.
        on(DistributedNotificationCenter.default(), .init("com.apple.screenIsUnlocked")) { $0.unlocked() }
        on(.default, .NSSystemClockDidChange) { $0.plan(again: true) }
        settings = SettingsObserver { [weak self] in self?.plan() }
        plan()
    }

    public func deactivate() async {
        for (center, token) in tokens { center.removeObserver(token) }
        tokens = []
        settings = nil
        schedule?.cancel()
        schedule = nil
        scheduled = nil
        context = nil
    }

    public func perform(command id: String) async {
        guard id == "show" else { return }
        if Self.message.isEmpty { openSettings?() } else { show() }
    }

    static var message: String {
        String((UserDefaults.standard.string(forKey: messageKey) ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(longest))
    }

    func show() {
        problem = nil
        let text = Self.message
        guard !text.isEmpty else { return }
        guard mayShow?() ?? true else { return problem = "Something more important is on the notch. Try again in a moment." }
        context?.publish(key: "message", content: Self.content(text, at: Date()), lifetime: .transient(seconds: Self.shownFor(text)), requestsPeek: true)
    }

    static func shownFor(_ text: String) -> Double { Typing(start: Date(), speed: Double(max(1, speed.value))).duration(of: text) + 3 }

    static func content(_ text: String, at now: Date) -> ActivityContent {
        // A moment for the notch to grow first.
        ActivityContent(leading: .symbol("quote.opening", tint: .accent), trailing: .symbol("quote.closing", tint: .accent), accessibilityLabel: text, headline: text,
                        typing: Typing(start: now.addingTimeInterval(0.4), speed: Double(max(1, speed.value))))
    }

    private func woke() {
        guard Self.onWake.value != 0 else { return }
        let isLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        hasJustWoken = isLocked
        guard !isLocked else { return }
        Task { [weak self] in
            // Displays come back one after the other.
            try? await Task.sleep(for: .seconds(2))
            self?.show()
        }
    }

    private func unlocked() {
        guard hasJustWoken else { return }
        hasJustWoken = false
        show()
    }

    private func plan(again: Bool = false) {
        let wanted = Self.daily.value != 0 ? Self.time.value : nil
        guard again || wanted != scheduled else { return }
        scheduled = wanted
        schedule?.cancel()
        guard let wanted else { return }
        schedule = Task { [weak self] in
            while let next = DailyTime.next(wanted, after: Date()) {
                try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow), tolerance: .seconds(1))
                guard !Task.isCancelled else { return }
                // The Mac slept through it: a good morning at noon is worse than none.
                if abs(next.timeIntervalSinceNow) < 120 { self?.show() }
                // Not the same minute again.
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
            }
        }
    }
}
