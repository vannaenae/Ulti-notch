import AppKit
import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Buttons for things the Mac can already do, and for the user's own shortcuts.
@MainActor
@Observable
public final class ControlsModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.controls",
        name: "Controls",
        summary: "Buttons for your Mac: keep it awake, mute the microphone, capture the screen, pick a colour\(Edition.isAppStore ? "" : ", dark mode, lock, and your own shortcuts").",
        symbolName: "switch.2",
        commands: Control.available.filter { $0 != .mute }.map { CommandDescriptor(id: $0.rawValue, title: $0.title, keywords: $0.keywords, symbolName: $0.symbol) }
            + awakeCommands,
        services: [MicService.key.name, PowerService.key.name],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { ControlsModule() }
    }

    enum Control: String, CaseIterable, Identifiable {
        case awake, dark, mute, lock, capture, color

        static var available: [Control] { allCases.filter { !Edition.isAppStore || ($0 != .dark && $0 != .lock) } }
        var id: String { rawValue }
        var shown: NumberSetting { NumberSetting("controls.show.\(rawValue)", 1) }

        var label: String {
            switch self {
            case .awake: "Keep awake"
            case .dark: "Dark mode"
            case .mute: "Mute mic"
            case .lock: "Lock"
            case .capture: "Capture"
            case .color: "Pick colour"
            }
        }

        var title: String {
            switch self {
            case .awake: "Keep the Mac awake, or let it sleep"
            case .dark: "Dark mode on or off"
            case .mute: "Mute or unmute the microphone"
            case .lock: "Lock the screen"
            case .capture: "Take a screenshot or record the screen"
            case .color: "Pick a colour from the screen"
            }
        }

        var keywords: [String] {
            switch self {
            case .awake: ["caffeine", "sleep", "display"]
            case .dark: ["light", "appearance", "theme"]
            case .mute: ["microphone", "silence"]
            case .lock: ["screen", "away"]
            case .capture: ["screenshot", "record", "video", "picture"]
            case .color: ["color", "hex", "eyedropper", "copy"]
            }
        }

        var symbol: String {
            switch self {
            case .awake: "cup.and.saucer.fill"
            case .dark: "circle.lefthalf.filled"
            case .mute: "mic.slash.fill"
            case .lock: "lock.fill"
            case .capture: "camera.viewfinder"
            case .color: "eyedropper"
            }
        }
    }

    struct AwakeChoice: Identifiable {
        let id: String, name: String, minutes: Int?
        /// Also in the command palette.
        var isCommand = false
    }

    static let awakeChoices = [
        AwakeChoice(id: "awake.30", name: "30 min", minutes: 30),
        AwakeChoice(id: "awake.60", name: "1 hour", minutes: 60, isCommand: true),
        AwakeChoice(id: "awake.120", name: "2 hours", minutes: 120, isCommand: true),
        AwakeChoice(id: "awake.300", name: "5 hours", minutes: 300),
        AwakeChoice(id: "awake.always", name: "Until I stop it", minutes: nil),
    ]
    private static var awakeCommands: [CommandDescriptor] {
        awakeChoices.filter(\.isCommand).map { CommandDescriptor(id: $0.id, title: "Keep awake for \($0.name)", keywords: Control.awake.keywords, symbolName: Control.awake.symbol) }
    }
    static let awakeStopsWhenLowKey = "controls.awake.stopsWhenLow"

    static let shortcutsKey = "controls.shortcuts"
    static var chosenShortcuts: [String] {
        get { UserDefaults.standard.stringArray(forKey: shortcutsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: shortcutsKey) }
    }

    private(set) var controls: [Control] = Control.available
    var shortcuts: [String] = []
    private(set) var running: Set<String> = []
    var keepAwake = KeepAwake()
    var isAwake: Bool { keepAwake.isOn }
    private(set) var isDark = MacControls.isDark
    private(set) var isMuted = false
    /// Something went wrong, said on the page for a moment.
    var notice: String?
    @ObservationIgnored public var openSettings: (() -> Void)?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var mic: MicService?
    @ObservationIgnored private var subscription: Int?
    @ObservationIgnored private var power: PowerService?
    @ObservationIgnored private var powerSubscription: Int?
    /// What keeps the Mac awake. Ends by itself if UltiNotch quits.
    @ObservationIgnored private(set) var activity: (any NSObjectProtocol)?
    @ObservationIgnored private var alarm: Task<Void, Never>?
    @ObservationIgnored private var appearance: (any NSObjectProtocol)?
    @ObservationIgnored private var settings: SettingsObserver?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        mic = context.acquire(MicService.key)
        subscription = mic?.changes.subscribe { [weak self] in self?.isMuted = $0.isMuted }
        isMuted = mic?.state.isMuted ?? false
        power = context.acquire(PowerService.key)
        powerSubscription = power?.changes.subscribe { [weak self] _ in self?.checkAwake() }
        appearance = DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isDark = MacControls.isDark }
        }
        settings = SettingsObserver { [weak self] in self?.reload() }
        reload()
    }

    public func deactivate() async {
        if let subscription { mic?.changes.unsubscribe(subscription) }
        mic?.endLastingMute()
        if let appearance { DistributedNotificationCenter.default().removeObserver(appearance) }
        stopAwake()
        if let powerSubscription { power?.changes.unsubscribe(powerSubscription) }
        noticeTask?.cancel()
        subscription = nil
        powerSubscription = nil
        power = nil
        appearance = nil
        settings = nil
        mic = nil
        context = nil
    }

    private func reload() {
        let controls = Control.available.filter { $0.shown.value != 0 }
        if controls != self.controls { self.controls = controls }
        let shortcuts = Edition.isAppStore ? [] : Self.chosenShortcuts
        if shortcuts != self.shortcuts { self.shortcuts = shortcuts }
        checkAwake()
    }

    func isOn(_ control: Control) -> Bool {
        switch control {
        case .awake: isAwake
        case .dark: isDark
        case .mute: isMuted
        case .lock, .capture, .color: false
        }
    }

    public func perform(command id: String) async {
        if let choice = Self.awakeChoices.first(where: { $0.id == id }), let minutes = choice.minutes {
            startAwake(minutes: minutes)
            return report("Your Mac stays awake for \(choice.name)", symbol: Control.awake.symbol)
        }
        guard let control = Control(rawValue: id) else { return }
        await perform(control)
        // From the keyboard there's no button to look at, so say what happened.
        if control == .awake { report(isAwake ? "Your Mac stays awake" : "Your Mac can sleep again", symbol: control.symbol) }
    }

    func perform(_ control: Control) async {
        switch control {
        case .awake: if isAwake { stopAwake() } else { startAwake(minutes: nil) }
        case .dark:
            if await !MacControls.toggleDark() { say("macOS said no. Allow UltiNotch under Privacy & Security, Automation") }
        case .mute:
            let wasMuted = isMuted
            mic?.toggleMute()
            if !wasMuted, !isMuted { say("This microphone can't be muted from here") }
        case .lock:
            if MacControls.canLock { MacControls.lock() } else { say("This version of macOS won't let UltiNotch lock the screen") }
        case .capture:
            if await !MacControls.openCapture() { say("The Screenshot app didn't open") }
        case .color: pickColor()
        }
    }

    func run(shortcut name: String) async {
        guard running.insert(name).inserted else { return }
        let worked = await MacControls.run(shortcut: name)
        running.remove(name)
        if !worked { say("“\(name)” didn't finish. Try it in the Shortcuts app") }
    }

    /// Without minutes, until it's stopped.
    func startAwake(minutes: Int?) {
        keepAwake.start(minutes: minutes, now: Date())
        updateActivity()
        alarm?.cancel()
        alarm = Task { [weak self] in
            // This sleep also counts the time the Mac itself is asleep, so a missed end comes right after waking.
            while !Task.isCancelled, let left = self?.keepAwake.secondsLeft(at: Date()), left > 0 {
                try? await Task.sleep(for: .seconds(left))
            }
            if !Task.isCancelled { self?.checkAwake() }
        }
    }

    func stopAwake() {
        alarm?.cancel()
        alarm = nil
        keepAwake.stop()
        updateActivity()
    }

    /// The time may be up, or the battery or a setting changed.
    private func checkAwake() {
        var rules = keepAwake
        if let battery = power?.snapshot {
            rules.percent = battery.hasBattery ? Int((battery.level * 100).rounded()) : nil
            rules.isPluggedIn = battery.isPluggedIn
        }
        rules.lowPercent = NumberSetting(Self.awakeStopsWhenLowKey, 1).value != 0 ? BatteryModule.low.value : nil
        let ending = rules.check(at: Date())
        if rules != keepAwake { keepAwake = rules }
        guard let ending else { return }
        stopAwake()
        switch ending {
        case .timeUp: report("Your Mac can sleep again", symbol: Control.awake.symbol)
        case .lowBattery: report("Battery is low, so your Mac can sleep again", symbol: "battery.25percent")
        }
    }

    private func updateActivity() {
        if isAwake, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Keep awake is on in UltiNotch")
        } else if !isAwake, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    private func pickColor() {
        NSColorSampler().show { [weak self] color in
            guard let hex = color.flatMap(MacControls.hex) else { return }
            Task { @MainActor in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(hex, forType: .string)
                self?.report("\(hex) copied", symbol: "eyedropper")
            }
        }
    }

    private func say(_ text: String) {
        notice = text
        report(text, symbol: "exclamationmark.triangle.fill")
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func report(_ text: String, symbol: String) {
        context?.publish(key: "report", content: ActivityContent(leading: .symbol(symbol), trailing: .none, accessibilityLabel: text, headline: text),
                         priority: .high, lifetime: .transient(seconds: 2.5), requestsPeek: true)
    }

    public func expandedView() -> AnyView? { AnyView(ControlsView(module: self)) }
}

struct ControlsView: View {
    let module: ControlsModule
    /// Shows how long to keep awake instead of the buttons. Forgotten when the page closes.
    @State var isChoosing = false

    var body: some View {
        Group {
            if isChoosing, !module.isAwake { choices } else { tiles }
        }
        .overlay(alignment: .bottom) {
            if let notice = module.notice {
                Text(notice).font(.system(size: 11, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.2)))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: module.notice)
    }

    private var tiles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(module.controls) { control in
                    if control == .awake {
                        awakeTile
                    } else {
                        ControlTile(symbol: control.symbol, label: control.label, help: control.title, isOn: module.isOn(control), tint: control == .mute ? .red : .islandAccent) {
                            await module.perform(control)
                        }
                        .accessibilityIdentifier("control.\(control.id)")
                    }
                }
                ForEach(module.shortcuts, id: \.self) { name in
                    ControlTile(symbol: "square.stack.3d.up.fill", label: name, help: "Run “\(name)”", isOn: module.running.contains(name), tint: .islandAccent) { await module.run(shortcut: name) }
                }
                if module.shortcuts.isEmpty, !Edition.isAppStore {
                    ControlTile(symbol: "plus", label: "Add shortcut", help: "Choose from your shortcuts in Settings", isOn: false, tint: .islandAccent) { module.openSettings?() }
                        .accessibilityIdentifier("control.add")
                }
            }
        }
    }

    /// The way back comes first, where "Keep awake" was, so a double-click can't start anything.
    private var choices: some View {
        LazyHGrid(rows: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
            ControlTile(symbol: "chevron.left", label: "Back", help: "Back to the buttons", isOn: false, tint: .islandAccent) { isChoosing = false }
            ForEach(ControlsModule.awakeChoices) { choice in
                ControlTile(symbol: choice.minutes == nil ? "infinity" : "clock", label: choice.name, help: "Keep the Mac awake", isOn: false, tint: .islandAccent) {
                    module.startAwake(minutes: choice.minutes)
                    isChoosing = false
                }
                .accessibilityIdentifier("control.\(choice.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var awakeTile: some View {
        if let began = module.keepAwake.began {
            // Counts from the start, so it changes exactly when a minute has gone.
            TimelineView(.periodic(from: began, by: 60)) { context in
                tile(timeLeft: module.keepAwake.shortTimeLeft(at: context.date))
            }
        } else {
            tile(timeLeft: nil)
        }
    }

    /// "Keep awake" takes two lines, so with the time under it there's only room for "Awake".
    private func tile(timeLeft: String?) -> some View {
        let control = ControlsModule.Control.awake
        return ControlTile(symbol: control.symbol, label: timeLeft == nil ? control.label : "Awake", help: control.title,
                           isOn: module.isAwake, tint: .islandAccent, timeLeft: timeLeft) {
            if module.isAwake { module.stopAwake() } else { isChoosing = true }
        }
        .accessibilityIdentifier("control.awake")
    }
}

/// Four across fill the page; more scroll.
private struct ControlTile: View {
    let symbol: String, label: String, help: String, isOn: Bool, tint: Color
    var timeLeft: String? = nil
    let action: @MainActor () async -> Void
    @State private var isHovering = false

    var body: some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(isOn ? tint : .white.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 11, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.85)
                    if let timeLeft {
                        Text(timeLeft).font(.system(size: 10)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(width: 131)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(isHovering ? 0.14 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(timeLeft.map { "\(label), \($0) left" } ?? label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Which buttons to show, for the feature's page in Settings.
struct ControlOptions: View {
    @State private var found: [String] = []
    @State private var chosen = ControlsModule.chosenShortcuts
    @AppStorage(ControlsModule.awakeStopsWhenLowKey) private var stopsWhenLow = true
    @AppStorage(BatteryModule.low.key) private var low = BatteryModule.low.standard

    var body: some View {
        Section("Buttons") {
            ForEach(ControlsModule.Control.available) { ButtonRow(control: $0) }
        }
        Section {
            Toggle(isOn: $stopsWhenLow) {
                Explained(title: "Stop keeping awake when the battery is low", detail: "At \(low)%, unless it's plugged in. Choose the level under Battery.")
            }
        } header: {
            Text("Keep awake")
        } footer: {
            Text("Closing the lid still puts your Mac to sleep. Quitting UltiNotch stops keeping it awake.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        if !Edition.isAppStore {
            Section {
                ForEach(chosen, id: \.self) { name in
                    LabeledContent(name) { Button("Remove") { choose(chosen.filter { $0 != name }) } }
                }
                LabeledContent {
                    // In a menu, because people have dozens, and many only make sense on an iPhone.
                    Menu("Choose…") {
                        ForEach(found.filter { !chosen.contains($0) }, id: \.self) { name in Button(name) { choose(chosen + [name]) } }
                        Divider()
                        Button("Open Shortcuts") { if let url = URL(string: "shortcuts://") { NSWorkspace.shared.open(url) } }
                    }
                    .fixedSize()
                } label: { Explained(title: "Add a shortcut", detail: "From Apple's Shortcuts app. Only the ones you add show in the notch.") }
            } header: { Text("Shortcuts") }
            .task { found = await MacControls.shortcuts() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { found = await MacControls.shortcuts() }
            }
        }
    }

    private func choose(_ names: [String]) {
        chosen = names
        ControlsModule.chosenShortcuts = names
    }

    private struct ButtonRow: View {
        let control: ControlsModule.Control
        @AppStorage private var shown: Bool

        init(control: ControlsModule.Control) {
            self.control = control
            _shown = AppStorage(wrappedValue: true, control.shown.key)
        }

        var body: some View { Toggle(isOn: $shown) { Label(control.title, systemImage: control.symbol) } }
    }
}
