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
        surfaces: [.compact, .expanded],
        commands: Control.available.filter { $0 != .mute }.map { CommandDescriptor(id: $0.rawValue, title: $0.title, keywords: $0.keywords, symbolName: $0.symbol) },
        services: [MicService.key.name],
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

    static let shortcutsKey = "controls.shortcuts"
    static var chosenShortcuts: [String] {
        get { UserDefaults.standard.stringArray(forKey: shortcutsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: shortcutsKey) }
    }

    private(set) var controls: [Control] = Control.available
    var shortcuts: [String] = []
    private(set) var running: Set<String> = []
    var isAwake = false
    private(set) var isDark = MacControls.isDark
    private(set) var isMuted = false
    /// Something went wrong, said on the page for a moment.
    var notice: String?
    @ObservationIgnored public var openSettings: (() -> Void)?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var mic: MicService?
    @ObservationIgnored private var subscription: Int?
    @ObservationIgnored private var awake: (any NSObjectProtocol)?
    @ObservationIgnored private var appearance: (any NSObjectProtocol)?
    @ObservationIgnored private var settings: SettingsObserver?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        mic = context.acquire(MicService.key)
        subscription = mic?.changes.subscribe { [weak self] in self?.isMuted = $0.isMuted }
        isMuted = mic?.state.isMuted ?? false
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
        if isAwake { toggleAwake() }
        noticeTask?.cancel()
        subscription = nil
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
        guard let control = Control(rawValue: id) else { return }
        await perform(control)
        // From the keyboard there's no button to look at, so say what happened.
        if control == .awake { report(isAwake ? "Your Mac stays awake" : "Your Mac can sleep again", symbol: control.symbol) }
    }

    func perform(_ control: Control) async {
        switch control {
        case .awake: toggleAwake()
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

    /// Ends by itself if UltiNotch quits.
    private func toggleAwake() {
        if let awake {
            ProcessInfo.processInfo.endActivity(awake)
            self.awake = nil
        } else {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Keep awake is on in UltiNotch")
        }
        isAwake = awake != nil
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

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(module.controls) { control in
                    ControlTile(symbol: control.symbol, label: control.label, help: control.title, isOn: module.isOn(control), tint: control == .mute ? .red : .islandAccent) {
                        await module.perform(control)
                    }
                }
                ForEach(module.shortcuts, id: \.self) { name in
                    ControlTile(symbol: "square.stack.3d.up.fill", label: name, help: "Run “\(name)”", isOn: module.running.contains(name), tint: .islandAccent) { await module.run(shortcut: name) }
                }
                if module.shortcuts.isEmpty, !Edition.isAppStore {
                    ControlTile(symbol: "plus", label: "Add shortcut", help: "Choose from your shortcuts in Settings", isOn: false, tint: .islandAccent) { module.openSettings?() }
                }
            }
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
}

/// Four across fill the page; more scroll.
private struct ControlTile: View {
    let symbol: String, label: String, help: String, isOn: Bool, tint: Color
    let action: @MainActor () async -> Void
    @State private var isHovering = false

    var body: some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(isOn ? tint : .white.opacity(0.12)))
                Text(label).font(.system(size: 11, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(width: 101)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(isHovering ? 0.14 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Which buttons to show, for the feature's page in Settings.
struct ControlOptions: View {
    @State private var found: [String]?
    @State private var chosen = ControlsModule.chosenShortcuts

    var body: some View {
        Section("Buttons") {
            ForEach(ControlsModule.Control.available) { ButtonRow(control: $0) }
        }
        if !Edition.isAppStore {
            Section {
                // One that's gone from the Shortcuts app stays listed, so it can be switched off.
                ForEach(chosen.filter { found?.contains($0) != true } + (found ?? []), id: \.self) { name in
                    Toggle(name, isOn: Binding(get: { chosen.contains(name) }, set: { on in
                        chosen = on ? chosen + [name] : chosen.filter { $0 != name }
                        ControlsModule.chosenShortcuts = chosen
                    }))
                }
                if let found, found.isEmpty { Text("Make one in the Shortcuts app and it appears here.").foregroundStyle(.secondary) }
                LabeledContent {
                    Button("Open Shortcuts") { if let url = URL(string: "shortcuts://") { NSWorkspace.shared.open(url) } }
                } label: { Explained(title: "Your shortcuts", detail: "Switch on the ones you want in the notch.") }
            } header: { Text("Shortcuts") }
            .task { found = await MacControls.shortcuts() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { found = await MacControls.shortcuts() }
            }
        }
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
