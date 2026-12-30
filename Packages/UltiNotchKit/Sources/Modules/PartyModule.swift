import AppKit
import NotchModuleKit

/// Confetti from the notch. Short, behind whatever the notch shows, and only when asked for.
@MainActor
public final class PartyModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.party",
        name: "Party Mode",
        summary: "Two seconds of confetti from the notch. You choose what for.",
        symbolName: "party.popper.fill",
        commands: [CommandDescriptor(id: "celebrate", title: "Celebrate", keywords: ["party", "confetti", "hooray"], symbolName: "party.popper.fill")]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { PartyModule() }
    }

    static let onTimer = NumberSetting("party.onTimer", 0)
    static let onAgent = NumberSetting("party.onAgent", 0)
    static let sound = NumberSetting("party.sound", 0)

    public enum Reason: Sendable { case asked, timer, agent }

    /// Throws the confetti. Set by the app.
    public var throwConfetti: (@MainActor () -> Void)?
    /// False while someone is waiting for an answer. Set by the app.
    public var mayShow: (@MainActor () -> Bool)?

    public init() {}

    public func activate(context: ModuleContext) async throws {}
    public func deactivate() async {
        throwConfetti = nil
        mayShow = nil
    }

    public func perform(command id: String) async { if id == "celebrate" { celebrate(.asked) } }

    public func celebrate(_ reason: Reason) {
        switch reason {
        case .asked: break
        case .timer: guard Self.onTimer.value != 0 else { return }
        case .agent: guard Self.onAgent.value != 0 else { return }
        }
        guard mayShow?() ?? true else { return }
        throwConfetti?()
        if Self.sound.value != 0 { NSSound(named: "Hero")?.play() }
    }
}
