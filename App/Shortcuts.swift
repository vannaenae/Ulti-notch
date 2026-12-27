import AppKit
import Modules
import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Everything that can have a key combination.
enum ShortcutAction: String, CaseIterable, Identifiable {
    case palette, clipboard, note, mute, snapLeft, snapRight, snapFull
    var id: String { rawValue }

    /// The ones this edition has a feature for.
    static let offered: [ShortcutAction] = Edition.isAppStore ? [.palette, .clipboard, .note, .mute] : allCases

    var title: String {
        switch self {
        case .palette: "Command palette"
        case .clipboard: "Clipboard history"
        case .note: "Quick note"
        case .mute: "Mute microphone"
        case .snapLeft: "Window to the left half"
        case .snapRight: "Window to the right half"
        case .snapFull: "Window fills the screen"
        }
    }

    var detail: String {
        switch self {
        case .palette: "Type what you want to do."
        case .clipboard: "Search what you copied. Return copies the first match."
        case .note: "Opens your note, ready to type. Again closes it."
        case .mute: "In any call. Needs the Meeting Mute feature."
        case .snapLeft, .snapRight, .snapFull: "Needs the Window Snap feature. Works in full screen too."
        }
    }

    /// Control and Option together, because Option alone types symbols people need
    /// (# on British keyboards, brackets on German ones).
    var standard: Shortcut {
        switch self {
        case .palette: Shortcut(49, [.option], "Space")
        case .clipboard: Shortcut(9, [.control, .option], "V")
        case .note: Shortcut(45, [.control, .option], "N")
        case .mute: Shortcut(46, [.control, .option], "M")
        case .snapLeft: Shortcut(123, [.control, .option], "←")
        case .snapRight: Shortcut(124, [.control, .option], "→")
        case .snapFull: Shortcut(36, [.control, .option], "↩")
        }
    }
}

@MainActor
@Observable
final class ShortcutStore {
    private(set) var shortcuts: [ShortcutAction: Shortcut] = [:]
    var opensPages: Bool { didSet { UserDefaults.standard.set(opensPages, forKey: "shortcut.pages"); apply() } }
    /// macOS wouldn't give us these.
    private(set) var refused: Set<Shortcut> = []
    /// Off while a new combination is being typed, or the old one would fire instead.
    @ObservationIgnored var isPaused = false { didSet { apply() } }
    @ObservationIgnored var perform: (@MainActor (ShortcutAction) -> Void)?
    @ObservationIgnored var isAvailable: (@MainActor (ShortcutAction) -> Bool)?
    @ObservationIgnored var openPage: (@MainActor (Int) -> Void)?
    @ObservationIgnored private let keys = HotKeys()

    init() {
        let defaults = UserDefaults.standard
        opensPages = defaults.object(forKey: "shortcut.pages") == nil || defaults.bool(forKey: "shortcut.pages")
        for action in ShortcutAction.allCases {
            guard let saved = defaults.data(forKey: Self.key(action)) else {
                shortcuts[action] = action.standard
                continue
            }
            shortcuts[action] = try? JSONDecoder().decode(Shortcut.self, from: saved)
        }
        // An update can bring a standard combination that the user already gave to something else. Theirs wins.
        for action in ShortcutAction.allCases where defaults.data(forKey: Self.key(action)) == nil {
            if shortcuts.contains(where: { $0.key != action && $0.value == action.standard }) { shortcuts[action] = nil }
        }
    }

    private static func key(_ action: ShortcutAction) -> String { "shortcut.\(action.rawValue)" }

    /// Nil switches it off.
    func set(_ shortcut: Shortcut?, for action: ShortcutAction) {
        // One combination does one thing.
        for (other, used) in shortcuts where other != action && used == shortcut { save(nil, other) }
        save(shortcut, action)
        apply()
    }

    private func save(_ shortcut: Shortcut?, _ action: ShortcutAction) {
        shortcuts[action] = shortcut
        UserDefaults.standard.set(shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: Self.key(action))
    }

    func apply() {
        guard !isPaused else { return _ = keys.set([]) }
        var list: [(Shortcut, @MainActor () -> Void)] = []
        for action in ShortcutAction.allCases where isAvailable?(action) ?? false {
            guard let shortcut = shortcuts[action] else { continue }
            list.append((shortcut, { [weak self] in self?.perform?(action) }))
        }
        if opensPages {
            for (i, code) in [18, 19, 20, 21, 23].enumerated() {
                list.append((Shortcut(UInt32(code), [.control, .option], "\(i + 1)"), { [weak self] in self?.openPage?(i) }))
            }
        }
        // Control-Option is VoiceOver's own modifier; taking it would break the screen reader.
        if NSWorkspace.shared.isVoiceOverEnabled { list.removeAll { $0.0.modifiers.isSuperset(of: [.control, .option]) } }
        refused = Set(keys.set(list))
    }
}

struct ShortcutSettings: View {
    @Bindable var store: ShortcutStore

    var body: some View {
        Form {
            Section {
                ForEach(ShortcutAction.offered) { action in
                    LabeledContent {
                        ShortcutRecorder(store: store, action: action)
                    } label: {
                        Explained(title: action.title, detail: store.shortcuts[action].map(store.refused.contains) == true ? "Another app already uses this one." : action.detail)
                    }
                }
                Toggle(isOn: $store.opensPages) { Explained(title: "Open a page", detail: "⌃⌥1 to ⌃⌥5, in the order of the tabs.") }
            } footer: {
                Text("Click a shortcut to change it. Press Delete to switch it off.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ShortcutRecorder: View {
    let store: ShortcutStore
    let action: ShortcutAction
    @State private var monitor: Any?

    var body: some View {
        Button(monitor != nil ? "Press keys…" : store.shortcuts[action]?.label ?? "Off") { monitor == nil ? record() : finish() }
            .monospacedDigit()
            .onDisappear { finish() }
            .accessibilityLabel("Shortcut for \(action.title)")
    }

    private func record() {
        store.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            guard event.type == .keyDown else {
                MainActor.assumeIsolated { finish() }
                return event
            }
            let code = event.keyCode, flags = event.modifierFlags, typed = event.charactersIgnoringModifiers ?? ""
            MainActor.assumeIsolated { pressed(code, flags, typed) }
            return nil
        }
    }

    private func pressed(_ code: UInt16, _ flags: NSEvent.ModifierFlags, _ typed: String) {
        var modifiers = Shortcut.Modifiers()
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        let shortcut = Shortcut(UInt32(code), modifiers, Self.name(code, typed))
        if modifiers.isEmpty, code == 53 { return finish() }
        if modifiers.isEmpty, code == 51 || code == 117 {
            store.set(nil, for: action)
            return finish()
        }
        guard shortcut.isUsable else { return NSSound.beep() }
        store.set(shortcut, for: action)
        finish()
    }

    private func finish() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        store.isPaused = false
    }

    private static func name(_ code: UInt16, _ typed: String) -> String {
        [49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑"][code] ?? typed.uppercased()
    }
}
