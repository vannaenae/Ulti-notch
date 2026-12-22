import AppKit
import NotchModuleKit
import Observation
import SwiftUI

/// Focus timer. The countdown lives beside the notch; nothing ticks in the background.
@MainActor
@Observable
public final class TimerModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.timer",
        name: "Timer",
        summary: "Focus and break timers that count down beside the notch.",
        symbolName: "timer",
        surfaces: [.compact, .expanded],
        commands: [
            CommandDescriptor(id: "focus", title: "Start 25-minute focus", keywords: ["pomodoro", "timer"], symbolName: "timer"),
            CommandDescriptor(id: "break", title: "Start 5-minute timer", keywords: ["break", "quick"], symbolName: "cup.and.saucer.fill"),
            CommandDescriptor(id: "deep", title: "Start 50-minute timer", keywords: ["deep", "focus"], symbolName: "moon.stars.fill"),
            CommandDescriptor(id: "cancel", title: "Stop the timer", keywords: ["cancel", "end"], symbolName: "stop.fill"),
        ],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { TimerModule() }
    }

    struct Preset: Identifiable {
        let name: String, symbol: String, minutes: NumberSetting
        var id: String { name }
    }

    static let presets = [
        Preset(name: "Quick", symbol: "bolt.fill", minutes: NumberSetting("timer.quick", 5)),
        Preset(name: "Break", symbol: "cup.and.saucer.fill", minutes: NumberSetting("timer.break", 15)),
        Preset(name: "Focus", symbol: "brain.head.profile", minutes: NumberSetting("timer.focus", 25)),
        Preset(name: "Deep", symbol: "moon.stars.fill", minutes: NumberSetting("timer.deep", 50)),
    ]
    static let soundKey = "timer.sound"

    public private(set) var end: Date?
    /// Seconds left while paused.
    public private(set) var remaining: Double?
    public private(set) var total: Double = 0
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var alarm: Task<Void, Never>?

    public init() {}

    public func activate(context: ModuleContext) async throws { self.context = context }

    public func deactivate() async {
        cancel()
        context = nil
    }

    public func perform(command id: String) async {
        switch id {
        case "focus": start(minutes: 25)
        case "break": start(minutes: 5)
        case "deep": start(minutes: 50)
        case "cancel": cancel()
        default: break
        }
    }

    public func start(minutes: Double) {
        total = minutes * 60
        run(for: total)
    }

    func pause() {
        guard let end else { return }
        remaining = max(0, end.timeIntervalSinceNow)
        self.end = nil
        alarm?.cancel()
        context?.publish(key: "timer", content: ActivityContent(
            leading: .symbol("pause.fill", tint: .warning),
            trailing: .text(formatPlaybackTime(remaining ?? 0), tint: .warning),
            accessibilityLabel: "Timer paused"))
    }

    func resume() {
        if let remaining { run(for: remaining) }
    }

    func cancel() {
        alarm?.cancel()
        end = nil
        remaining = nil
        context?.withdraw(key: "timer")
    }

    private func run(for seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        self.end = end
        remaining = nil
        context?.publish(key: "timer", content: ActivityContent(
            leading: .symbol("timer", tint: .warning),
            trailing: .countdown(to: end, tint: .warning),
            accessibilityLabel: "Timer running"))
        alarm?.cancel()
        alarm = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    private func finish() {
        cancel()
        if NumberSetting(Self.soundKey, 1).value != 0 { NSSound(named: "Glass")?.play() }
        context?.publish(
            key: "done",
            content: ActivityContent(leading: .symbol("checkmark.circle.fill", tint: .positive), trailing: .text("Done", tint: .positive),
                                     accessibilityLabel: "Timer finished", headline: "Time's up"),
            priority: .high, lifetime: .transient(seconds: 6), requestsPeek: true)
    }

    public func expandedView() -> AnyView? { AnyView(TimerView(module: self)) }
}

struct TimerView: View {
    let module: TimerModule

    var body: some View {
        if module.end != nil || module.remaining != nil {
            HStack(spacing: 20) {
                TimelineView(.animation(minimumInterval: 0.5, paused: module.end == nil)) { context in
                    let left = module.end.map { max(0, $0.timeIntervalSince(context.date)) } ?? module.remaining ?? 0
                    ZStack {
                        Circle().stroke(.white.opacity(0.12), lineWidth: 6)
                        Circle().trim(from: 0, to: module.total > 0 ? left / module.total : 0)
                            .stroke(Color.orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(formatPlaybackTime(left.rounded(.up))).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    .frame(width: 82, height: 82)
                }
                HStack(spacing: 12) {
                    IslandButton(module.end == nil ? "play.fill" : "pause.fill", label: module.end == nil ? "Resume" : "Pause", size: 18) {
                        module.end == nil ? module.resume() : module.pause()
                    }
                    IslandButton("xmark", label: "Cancel timer", size: 15) { module.cancel() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 10) {
                ForEach(TimerModule.presets) { preset($0.name, Double($0.minutes.value), $0.symbol) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func preset(_ name: String, _ minutes: Double, _ symbol: String) -> some View {
        Button { module.start(minutes: minutes) } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.orange).frame(height: 18)
                Text("\(Int(minutes))").font(.system(size: 20, weight: .semibold, design: .rounded))
                Text(name).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity, maxHeight: 104)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(name), \(Int(minutes)) minutes")
    }
}
