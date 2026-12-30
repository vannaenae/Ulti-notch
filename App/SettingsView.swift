import Modules
import NotchModuleKit
import NotchShell
import ServiceManagement
import Services
import SwiftUI

/// A list on the left, one page each on the right, like System Settings.
struct SettingsView: View {
    @Bindable var model: AppModel
    private var page: String? { model.settingsPage }

    private static let tints: [Color] = [.pink, .red, .blue, .indigo, .purple, .green, .orange, .teal, .gray, .cyan, .brown, .mint, .blue, .red, .green, .orange, .teal, .gray, .indigo, .brown, .pink]

    var body: some View {
        // Not NavigationSplitView: it ignored the width and cut names short.
        HStack(spacing: 0) {
            List(selection: $model.settingsPage) {
                row("general", "General", "gearshape.fill", .gray)
                row("look", "Appearance", "paintbrush.fill", .blue)
                row("tabs", "Tabs", "rectangle.split.3x1.fill", .purple)
                row("shortcuts", "Shortcuts", "keyboard.fill", .indigo)
                Section("Features") {
                    ForEach(Array(model.descriptors.enumerated()), id: \.element.id) { i, feature in
                        row(feature.id.rawValue, feature.name, feature.symbolName, Self.tints[i % Self.tints.count], isOff: !model.isOn(feature.id))
                    }
                }
                Section { row("about", "About", "info.circle.fill", .gray) }
            }
            .listStyle(.sidebar)
            .frame(width: 250)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 780, height: 560)
    }

    private var feature: ModuleDescriptor? { model.descriptors.first { $0.id.rawValue == page } }

    @ViewBuilder
    private var detail: some View {
        if let feature {
            FeaturePage(model: model, feature: feature).id(feature.id)
        } else {
            switch page {
            case "look": AppearanceSettings(preferences: model.preferences)
            case "tabs": TabSettings(preferences: model.preferences, content: model.content)
            case "shortcuts": ShortcutSettings(store: model.shortcuts)
            case "about": AboutView()
            default: GeneralSettings(preferences: model.preferences, updater: model.updater)
            }
        }
    }

    private func row(_ id: String, _ name: String, _ symbol: String, _ tint: Color, isOff: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                .frame(width: 21, height: 21)
                .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(isOff ? AnyShapeStyle(.gray.opacity(0.45)) : AnyShapeStyle(tint.gradient)))
            Text(name).lineLimit(1)
            Spacer(minLength: 0)
            if isOff { Text("Off").font(.caption).foregroundStyle(.secondary) }
        }
        .tag(id)
    }
}

/// Shows what macOS says, not what was last pressed: it can be changed in System Settings too.
struct LoginSwitch: View {
    var detail = "Start UltiNotch when you sign in."
    /// Outside a form, a switch doesn't go to the end of its row by itself.
    var isWide = false
    @State private var status = SMAppService.mainApp.status

    var body: some View {
        Toggle(isOn: Binding(get: { status == .enabled }, set: { change($0) })) {
            Explained(title: "Open at login", detail: status == .requiresApproval ? "Waiting for you to allow it in System Settings, under Login Items." : detail)
                .frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
        }
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in status = SMAppService.mainApp.status }
    }

    private func change(_ on: Bool) {
        let app = SMAppService.mainApp
        do { try on ? app.register() : app.unregister() } catch {
            // Waiting for the user's approval also counts as an error. The page for that says enough.
            if app.status != .requiresApproval { NSAlert(error: error).runModal() }
        }
        status = app.status
        if on, status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: IslandPreferences
    let updater: Updater
    @AppStorage(MenuBarIcon.key) private var showsMenuBarIcon = true
    @State private var checksForUpdates = false

    var body: some View {
        Form {
            Section {
                LoginSwitch()
                if updater.isAvailable {
                    Toggle(isOn: $checksForUpdates) { Explained(title: "Update automatically", detail: "Checks once a day and asks before installing.") }
                        .onAppear { checksForUpdates = updater.checksAutomatically }
                        .onChange(of: checksForUpdates) { _, on in updater.checksAutomatically = on }
                    LabeledContent {
                        Button("Check Now") { updater.checkNow() }
                    } label: { Explained(title: "Updates", detail: "This is version \(AppModel.version).") }
                }
                Toggle(isOn: $showsMenuBarIcon) {
                    Explained(title: "Show in menu bar", detail: "When it's off, get here with the gear in the notch, or by opening UltiNotch again.")
                }
                .accessibilityIdentifier("settings.menuBarIcon")
            }
            Section("Opening the notch") {
                Toggle(isOn: $preferences.expandsOnHover) { Explained(title: "Open on hover", detail: "Off means click to open.") }
                if preferences.expandsOnHover {
                    LabeledContent {
                        Slider(value: $preferences.hoverDelay, in: 0...0.6).frame(width: 160)
                    } label: { Explained(title: "Hover delay", detail: "\(Int(preferences.hoverDelay * 1000)) ms before it opens.") }
                }
                LabeledContent {
                    Slider(value: $preferences.closeDelay, in: 0.1...3).frame(width: 160)
                } label: { Explained(title: "Stay open", detail: "\(preferences.closeDelay.formatted(.number.precision(.fractionLength(1)))) seconds after the pointer leaves, unless you're typing.") }
                Toggle(isOn: $preferences.swipes) { Explained(title: "Swipe gestures", detail: "Two fingers down to open, up to close, sideways to change tab.") }
                Toggle(isOn: $preferences.haptics) { Explained(title: "Haptic feedback", detail: "A light tap on the trackpad when it opens.") }
            }
            Section {
                LabeledContent {
                    Button("Quit UltiNotch") { NSApp.terminate(nil) }.accessibilityIdentifier("settings.quit")
                } label: { Explained(title: "Quit", detail: "Takes the notch away until you open UltiNotch again. What you copied is forgotten; files in the tray stay listed.") }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppearanceSettings: View {
    @Bindable var preferences: IslandPreferences

    var body: some View {
        Form {
            Section {
                LookPreview(preferences: preferences)
            }
            Section {
                Picker(selection: $preferences.style) {
                    Text("Solid").tag(IslandPreferences.Style.black)
                    Text("Glass").tag(IslandPreferences.Style.glass)
                } label: { Explained(title: "Style", detail: "Glass melts from black at the camera into your desktop.") }
                .pickerStyle(.segmented)
                if preferences.style == .black {
                    Picker(selection: $preferences.background) {
                        ForEach(IslandBackground.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    } label: { Explained(title: "Background", detail: "Black at the camera, then this. All dark enough to read on.") }
                }
                Picker(selection: $preferences.corners) {
                    ForEach(IslandPreferences.Corners.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                } label: { Explained(title: "Corners", detail: "Of the open notch.") }
                Picker(selection: $preferences.motion) {
                    ForEach(IslandPreferences.Motion.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                } label: { Explained(title: "Motion", detail: "How it opens. Reduce Motion in macOS comes first.") }
                LabeledContent {
                    Slider(value: $preferences.size, in: IslandPreferences.sizes, step: 0.05) { Text("Size") }
                        .labelsHidden().frame(width: 160)
                        .accessibilityIdentifier("settings.size")
                } label: { Explained(title: "Size when open", detail: "\(Int((preferences.size * 100).rounded()))%. Closed, it stays the size of the notch.") }
                Picker(selection: $preferences.accent) {
                    ForEach(IslandAccent.Choice.allCases, id: \.self) { Text($0 == .system ? "Same as macOS" : $0.rawValue.capitalized).tag($0) }
                } label: { Explained(title: "Colour", detail: "For buttons, switches and what's selected in the notch.") }
                LabeledContent {
                    Button("Reset") { preferences.resetLook() }.disabled(preferences.hasUsualLook)
                        .accessibilityIdentifier("settings.resetLook")
                } label: { Explained(title: "Usual look", detail: "Puts everything above back.") }
            }
            Section {
                Picker(selection: $preferences.announcementTime) {
                    Text("Never").tag(0.0)
                    Text("Short").tag(1.5)
                    Text("Normal").tag(2.5)
                    Text("Long").tag(4.0)
                } label: { Explained(title: "Names under the notch", detail: Edition.isAppStore ? "A new song or a finished download." : "A new song, a finished download, a coding session that's done. Questions always show.") }
                Picker(selection: $preferences.displays) {
                    Text("All displays").tag(IslandPreferences.Displays.all)
                    Text("MacBook only").tag(IslandPreferences.Displays.builtIn)
                } label: { Explained(title: "Show on", detail: "Screens without a notch get a matching island.") }
                Toggle(isOn: $preferences.hidesInFullScreen) {
                    Explained(title: "Hide in full screen", detail: "Point at the notch to bring it out. Off keeps it small, beside the camera. Screens without a notch always hide it: push the pointer against the middle of the top edge, or drag a file there.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Which tabs the open notch has, and their order.
private struct TabSettings: View {
    @Bindable var preferences: IslandPreferences
    let content: IslandContent

    var body: some View {
        Form {
            Section {
                ForEach(Array(content.pages.enumerated()), id: \.element.id) { i, page in
                    HStack(spacing: 10) {
                        Image(systemName: page.symbol).foregroundStyle(.secondary).frame(width: 22)
                        Text(page.title)
                        Spacer()
                        Button { move(i, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(i == 0).help("Move left").accessibilityLabel("Move \(page.title) left")
                        Button { move(i, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(i == content.pages.count - 1).help("Move right").accessibilityLabel("Move \(page.title) right")
                        Toggle(page.title, isOn: shows(page)).labelsHidden()
                            // One has to stay, or there'd be nothing to click.
                            .disabled(!page.isHidden && content.tabs.count == 1)
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                Text("Tabs, from left to right")
            } footer: {
                Text("Switching one off here only takes its tab away. The feature keeps working, and opens from the command palette. Features switched on under Features show up here.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Picker(selection: $preferences.opensOnLastPage) {
                    Text("The first tab").tag(false)
                    Text("Where I left it").tag(true)
                } label: { Explained(title: "Opens on", detail: Edition.isAppStore ? "Each time you open the notch." : "A question from Claude Code or Codex still comes first.") }
                LabeledContent {
                    Button("Reset") {
                        preferences.hiddenTabs = []
                        preferences.tabOrder = []
                    }
                    .disabled(preferences.hiddenTabs.isEmpty && preferences.tabOrder.isEmpty)
                } label: { Explained(title: "Usual tabs", detail: "Shows them all, in the order they come in.") }
            }
        }
        .formStyle(.grouped)
    }

    private func move(_ i: Int, by step: Int) {
        var ids = content.pages.map(\.id.rawValue)
        ids.swapAt(i, i + step)
        // Features that are off have no page now, but keep their place for when they're back.
        let here = Set(ids)
        var next = ids.makeIterator()
        let all = preferences.tabOrder + ids.filter { !preferences.tabOrder.contains($0) }
        preferences.tabOrder = all.compactMap { here.contains($0) ? next.next() : $0 }
    }

    private func shows(_ page: ModulePage) -> Binding<Bool> {
        Binding(get: { !page.isHidden }, set: { on in
            if on { preferences.hiddenTabs.remove(page.id.rawValue) } else { preferences.hiddenTabs.insert(page.id.rawValue) }
        })
    }
}

/// One feature: its switch, its choices, and what it needs from macOS.
private struct FeaturePage: View {
    let model: AppModel
    let feature: ModuleDescriptor

    private var needsAccessibility: Bool { feature.permissions.contains { $0.kind == .accessibility } }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { model.isOn(feature.id) },
                    set: { on in Task { await model.setEnabled(on, feature.id) } }
                )) { Explained(title: feature.name, detail: feature.summary) }
                if model.waiting.contains(feature.id) {
                    LabeledContent {
                        Button("Open System Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                        }
                    } label: { Explained(title: "Waiting for permission", detail: "Switch on UltiNotch under Accessibility.") }
                    LabeledContent {
                        Button("Ask Again") { HUDService.askForTrustAgain() }
                    } label: { Explained(title: "Already switched on?", detail: "macOS can forget after an update. This removes the old entry and asks again.") }
                    LabeledContent {
                        Button("Reopen UltiNotch") { AppModel.reopen() }
                    } label: { Explained(title: "Still waiting?", detail: "Sometimes macOS only passes it on to an app that has just opened.") }
                } else if needsAccessibility, !model.isOn(feature.id) {
                    Text("macOS will ask you to allow Accessibility.").font(.caption).foregroundStyle(.secondary)
                }
            }
            FeatureOptions(id: feature.id, module: model.instance(feature.id))
        }
        .formStyle(.grouped)
    }
}

private struct AboutView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("UltiNotch").font(.title2.bold())
            Text("Version \(AppModel.version)").foregroundStyle(.secondary)
            Text("Free and open source.").foregroundStyle(.secondary)
            if let url = URL(string: "https://github.com/vannaenae/Ulti-notch") { Link("View on GitHub", destination: url) }
            if let text = Bundle.main.object(forInfoDictionaryKey: "PrivacyPolicyURL") as? String, let url = URL(string: text) { Link("Privacy Policy", destination: url) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
