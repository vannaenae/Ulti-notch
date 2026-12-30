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
        // No minutes in the titles: people change them in Settings.
        commands: presets.map { CommandDescriptor(id: $0.id, title: "Start \($0.name.lowercased()) timer", keywords: ["pomodoro", "countdown"], symbolName: $0.symbol) }
            + [CommandDescriptor(id: "restart", title: "Start the last timer again", keywords: ["repeat", "restart", "same"], symbolName: "arrow.clockwise"),
               CommandDescriptor(id: "cancel", title: "Stop the timer", keywords: ["cancel", "end"], symbolName: "stop.fill")],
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
        Preset(name: "Break", symbol: "cup.and.saucer.fill", minutes: NumberSetting("timer.break", 10)),
        Preset(name: "Focus", symbol: "brain.head.profile", minutes: NumberSetting("timer.focus", 25)),
        Preset(name: "Deep", symbol: "moon.stars.fill", minutes: NumberSetting("timer.deep", 50)),
    ]
    /// What the user set for one of the start commands.
    public static func minutes(for command: String) -> Int? {
        command == "restart" ? last.value : presets.first { $0.id == command }?.minutes.value
    }
    static let custom = NumberSetting("timer.custom", 30)
    static let last = NumberSetting("timer.last", 25)
    static let lengths = 1...180
    static let sound = NumberSetting("timer.sound", 0)

    public private(set) var end: Date?
    /// Seconds left while paused.
    public private(set) var remaining: Double?
    public private(set) var total: Double = 0
    /// When the last one ran out, until the user says Done.
    private(set) var finishedAt: Date?
    @ObservationIgnored public var onFinish: (@MainActor () -> Void)?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var alarm: Task<Void, Never>?
    @ObservationIgnored private var clockObserver: NSObjectProtocol?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        // The end is a time of day, so when the clock is corrected the wait is worked out again.
        clockObserver = NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.wait() }
        }
    }

    public func deactivate() async {
        if let clockObserver { NotificationCenter.default.removeObserver(clockObserver) }
        clockObserver = nil
        cancel()
        dismiss()
        context = nil
    }

    /// Time's up and nobody has said Done. After ten minutes it's old news.
    public func needsAnswer(at now: Date = Date()) -> Bool { finishedAt.map { now.timeIntervalSince($0) < 600 } ?? false }

    public func perform(command id: String) async {
        if let minutes = Self.minutes(for: id) { start(minutes: Double(minutes)) } else if id == "cancel" { cancel() }
    }

    public func start(minutes: Double) {
        total = minutes * 60
        let whole = Int(minutes)
        if Self.lengths.contains(whole), Self.last.value != whole { UserDefaults.standard.set(whole, forKey: Self.last.key) }
        run(for: total)
    }

    /// Five more minutes. They don't become the last timer: starting that again means the real one.
    func addFive() {
        total = 300
        run(for: total)
    }

    func dismiss() {
        finishedAt = nil
        context?.withdraw(key: "done")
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
        dismiss()
        context?.publish(key: "timer", content: ActivityContent(
            leading: .ring(from: end.addingTimeInterval(-total), to: end, tint: .warning),
            trailing: .countdown(to: end, tint: .warning),
            accessibilityLabel: "Timer running"))
        wait()
    }

    /// Nothing ticks: it sleeps until the end, also while the Mac does.
    private func wait() {
        alarm?.cancel()
        guard end != nil else { return }
        alarm = Task { [weak self] in
            while let left = self?.end?.timeIntervalSinceNow, left > 0 {
                try? await Task.sleep(for: .seconds(left))
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    private func finish() {
        guard let end else { return }
        cancel()
        finishedAt = end
        if Self.sound.value != 0 { NSSound(named: "Glass")?.play() }
        // The Mac slept through it: say when it was.
        let headline = Date().timeIntervalSince(end) > 60 ? "Your timer ended at \(end.formatted(date: .omitted, time: .shortened))" : "Time's up"
        context?.publish(
            key: "done",
            content: ActivityContent(leading: .symbol("checkmark.circle.fill", tint: .positive), trailing: .text("Done", tint: .positive),
                                     accessibilityLabel: "Timer finished", headline: headline, isAlarm: true),
            // Above a volume bar or the like, which would hide it.
            priority: .critical, lifetime: .transient(seconds: 10), requestsPeek: true)
        onFinish?()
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
                    IslandButton(module.end == nil ? "play.fill" : "pause.fill", label: module.end == nil ? "Resume" : "Pause", size: 20) {
                        module.end == nil ? module.resume() : module.pause()
                    }
                    IslandButton("xmark", label: "Cancel timer", size: 17) { module.cancel() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if module.needsAnswer() {
            VStack(spacing: 10) {
                Text("Time's up").font(.system(size: 18, weight: .semibold, design: .rounded))
                HStack(spacing: 8) {
                    Button("Done") { module.dismiss() }.buttonStyle(PillStyle(tint: .orange))
                    Button("+5 min") { module.addFive() }.buttonStyle(PillStyle())
                        .accessibilityLabel("Five more minutes")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 8) {
                ForEach(TimerModule.presets) { preset($0.name, Double($0.minutes.value), $0.symbol) }
                CustomTime(module: module)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func preset(_ name: String, _ minutes: Double, _ symbol: String) -> some View {
        Button { module.start(minutes: minutes) } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(.orange).frame(height: 21)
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

/// Any length: the buttons change it, holding them down goes fast, and the rest starts it.
private struct CustomTime: View {
    let module: TimerModule
    @AppStorage(TimerModule.custom.key) private var minutes = TimerModule.custom.standard

    var body: some View {
        VStack(spacing: 3) {
            Button { module.start(minutes: Double(minutes)) } label: {
                VStack(spacing: 3) {
                    Image(systemName: "play.fill").font(.system(size: 15)).foregroundStyle(.orange).frame(height: 21)
                    Text("\(minutes)").font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Start \(minutes) minutes")
            HStack(spacing: 6) {
                step("minus", "One minute less", -1)
                step("plus", "One minute more", 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 104)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))
    }

    private func step(_ symbol: String, _ label: String, _ change: Int) -> some View {
        Button { minutes = min(max(minutes + change, TimerModule.lengths.lowerBound), TimerModule.lengths.upperBound) } label: {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).frame(width: 24, height: 16)
                .background(Capsule().fill(.white.opacity(0.12))).contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}
