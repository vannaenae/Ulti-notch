import Modules
import NotchModuleKit
import NotchShell
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    /// `-demoTab shortcuts` picks one at launch, for screenshots.
    @State private var tab = UserDefaults.standard.string(forKey: "demoTab") ?? "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings(preferences: model.preferences, updater: model.updater).tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            FeatureSettings(model: model).tabItem { Label("Features", systemImage: "square.grid.2x2") }.tag("features")
            ShortcutSettings(store: model.shortcuts).tabItem { Label("Shortcuts", systemImage: "keyboard") }.tag("shortcuts")
            AboutView().tabItem { Label("About", systemImage: "info.circle") }.tag("about")
        }
        .frame(width: 500, height: 520)
    }
}

/// Every setting explains itself in one line.
struct Explained: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: IslandPreferences
    let updater: Updater
    @State private var checksForUpdates = false
    @AppStorage(MediaModule.announceKey) private var announcesSongs = false
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $launchesAtLogin) { Explained(title: "Open at login", detail: "Start Ulti Notch when you sign in.") }
                    .onChange(of: launchesAtLogin) { _, on in
                        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {}
                        launchesAtLogin = SMAppService.mainApp.status == .enabled
                    }
                if updater.isAvailable {
                    Toggle(isOn: $checksForUpdates) { Explained(title: "Update automatically", detail: "Checks once a day and asks before installing.") }
                        .onAppear { checksForUpdates = updater.checksAutomatically }
                        .onChange(of: checksForUpdates) { _, on in updater.checksAutomatically = on }
                }
            }
            Section("Look") {
                Picker(selection: $preferences.style) {
                    Text("Black").tag(IslandPreferences.Style.black)
                    Text("Glass").tag(IslandPreferences.Style.glass)
                } label: { Explained(title: "Style", detail: "Glass melts from black at the camera into your desktop.") }
                .pickerStyle(.segmented)
                Picker(selection: $preferences.displays) {
                    Text("All displays").tag(IslandPreferences.Displays.all)
                    Text("MacBook only").tag(IslandPreferences.Displays.builtIn)
                } label: { Explained(title: "Show on", detail: "Screens without a notch get a matching island.") }
                Toggle(isOn: $preferences.hidesInFullScreen) {
                    Explained(title: "Hide in full screen", detail: "Stay out of the way of films, games and slides.")
                }
            }
            Section("Behaviour") {
                Toggle(isOn: $preferences.expandsOnHover) { Explained(title: "Open on hover", detail: "Off means click to open.") }
                if preferences.expandsOnHover {
                    LabeledContent {
                        Slider(value: $preferences.hoverDelay, in: 0...0.6).frame(width: 160)
                    } label: { Explained(title: "Hover delay", detail: "\(Int(preferences.hoverDelay * 1000)) ms before it opens.") }
                }
                Toggle(isOn: $preferences.haptics) { Explained(title: "Haptic feedback", detail: "A light tap on the trackpad when it opens.") }
                Toggle(isOn: $announcesSongs) { Explained(title: "Announce new songs", detail: "Show the title under the notch for a moment when the song changes.") }
            }
        }
        .formStyle(.grouped)
    }
}

private struct FeatureSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            ForEach(model.descriptors) { descriptor in
                Toggle(isOn: Binding(
                    get: { model.isOn(descriptor.id) },
                    set: { on in Task { await model.setEnabled(on, descriptor.id) } }
                )) {
                    Label {
                        Explained(title: descriptor.name, detail: detail(descriptor))
                    } icon: {
                        Image(systemName: descriptor.symbolName).foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func detail(_ descriptor: ModuleDescriptor) -> String {
        if model.waiting.contains(descriptor.id) {
            return "Waiting: allow Ulti Notch in System Settings → Privacy & Security → Accessibility."
        }
        return descriptor.summary
    }
}

private struct AboutView: View {
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Ulti Notch").font(.title2.bold())
            Text("Version \(version)").foregroundStyle(.secondary)
            Text("Free and open source. Nothing you do leaves your Mac.").foregroundStyle(.secondary)
            if let url = URL(string: "https://github.com/vannaenae/Ulti-notch") { Link("View on GitHub", destination: url) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One screen: what it is, the three gestures, and the one feature that needs a permission.
struct WelcomeView: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text("Your notch does things now").font(.title.bold())
            }
            VStack(alignment: .leading, spacing: 16) {
                tip("cursorarrow.motionlines", "Point at the notch", "It opens. Move away and it closes.")
                tip("tray.and.arrow.down.fill", "Drag a file to it", "It holds the file until you need it.")
                tip("keyboard", "Press \(model.shortcuts.shortcuts[.palette]?.label ?? "⌥Space")", "Type what you want to do.")
                tip("hand.draw.fill", "Swipe with two fingers", "Left and right to change page.")
            }
            Toggle(isOn: Binding(
                get: { model.isOn(HUDModule.descriptor.id) },
                set: { on in Task { await model.setEnabled(on, HUDModule.descriptor.id) } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Replace the volume and brightness pop-up").fontWeight(.medium)
                    Text("Optional. macOS will ask you to allow Accessibility.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5)))
            Button {
                close()
                model.openIsland()
            } label: { Text("Try it").frame(maxWidth: .infinity) }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 400)
    }

    private func tip(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor).frame(width: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.semibold)
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }
}
