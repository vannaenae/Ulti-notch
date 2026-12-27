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

    private static let tints: [Color] = [.pink, .red, .blue, .indigo, .purple, .green, .orange, .teal, .gray, .cyan, .brown, .mint, .blue, .red, .green]

    var body: some View {
        // Not NavigationSplitView: it ignored the width and cut names short.
        HStack(spacing: 0) {
            List(selection: $model.settingsPage) {
                row("general", "General", "gearshape.fill", .gray)
                row("look", "Appearance", "paintbrush.fill", .blue)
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

private struct GeneralSettings: View {
    @Bindable var preferences: IslandPreferences
    let updater: Updater
    @AppStorage(MenuBarIcon.key) private var showsMenuBarIcon = true
    @State private var checksForUpdates = false
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $launchesAtLogin) { Explained(title: "Open at login", detail: "Start UltiNotch when you sign in.") }
                    .onChange(of: launchesAtLogin) { _, on in
                        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {}
                        launchesAtLogin = SMAppService.mainApp.status == .enabled
                    }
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
            }
            Section("Opening the notch") {
                Toggle(isOn: $preferences.expandsOnHover) { Explained(title: "Open on hover", detail: "Off means click to open.") }
                if preferences.expandsOnHover {
                    LabeledContent {
                        Slider(value: $preferences.hoverDelay, in: 0...0.6).frame(width: 160)
                    } label: { Explained(title: "Hover delay", detail: "\(Int(preferences.hoverDelay * 1000)) ms before it opens.") }
                }
                Toggle(isOn: $preferences.haptics) { Explained(title: "Haptic feedback", detail: "A light tap on the trackpad when it opens.") }
            }
            Section {
                LabeledContent {
                    Button("Quit UltiNotch") { NSApp.terminate(nil) }
                } label: { Explained(title: "Quit", detail: "Takes the notch away until you open UltiNotch again.") }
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
                Picker(selection: $preferences.style) {
                    Text("Black").tag(IslandPreferences.Style.black)
                    Text("Glass").tag(IslandPreferences.Style.glass)
                } label: { Explained(title: "Style", detail: "Glass melts from black at the camera into your desktop.") }
                .pickerStyle(.segmented)
                LabeledContent {
                    HStack {
                        Slider(value: $preferences.size, in: IslandPreferences.sizes, step: 0.05) { Text("Size") }
                            .labelsHidden().frame(width: 160)
                        Button("Reset") { preferences.size = 1 }.disabled(abs(preferences.size - 1) < 0.01)
                    }
                } label: { Explained(title: "Size when open", detail: "\(Int((preferences.size * 100).rounded()))%. Closed, it stays the size of the notch.") }
            }
            Section {
                Picker(selection: $preferences.displays) {
                    Text("All displays").tag(IslandPreferences.Displays.all)
                    Text("MacBook only").tag(IslandPreferences.Displays.builtIn)
                } label: { Explained(title: "Show on", detail: "Screens without a notch get a matching island.") }
                Toggle(isOn: $preferences.hidesInFullScreen) {
                    Explained(title: "Hide in full screen", detail: "Point at the notch or click it to bring it out. Off keeps it small, beside the camera. Screens without a notch always hide it. Drag a file to the top middle to bring it out.")
                }
            }
        }
        .formStyle(.grouped)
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
