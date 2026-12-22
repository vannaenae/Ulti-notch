import Modules
import NotchModuleKit
import NotchShell
import ServiceManagement
import SwiftUI

/// A list on the left, one page each on the right, like System Settings.
struct SettingsView: View {
    let model: AppModel
    /// `-demoTab shortcuts` picks one at launch, for screenshots.
    @State private var page: String? = UserDefaults.standard.string(forKey: "demoTab") ?? "general"

    private static let tints: [Color] = [.pink, .red, .blue, .indigo, .purple, .green, .orange, .teal, .gray, .cyan, .brown, .mint, .blue, .red, .green]

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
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
            .navigationSplitViewColumnWidth(230)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail.navigationTitle(title)
        }
        .frame(width: 760, height: 560)
    }

    private var feature: ModuleDescriptor? { model.descriptors.first { $0.id.rawValue == page } }
    private var title: String { feature?.name ?? ["look": "Appearance", "shortcuts": "Shortcuts", "about": "About"][page ?? ""] ?? "General" }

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
    @State private var checksForUpdates = false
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
            Section("Opening the notch") {
                Toggle(isOn: $preferences.expandsOnHover) { Explained(title: "Open on hover", detail: "Off means click to open.") }
                if preferences.expandsOnHover {
                    LabeledContent {
                        Slider(value: $preferences.hoverDelay, in: 0...0.6).frame(width: 160)
                    } label: { Explained(title: "Hover delay", detail: "\(Int(preferences.hoverDelay * 1000)) ms before it opens.") }
                }
                Toggle(isOn: $preferences.haptics) { Explained(title: "Haptic feedback", detail: "A light tap on the trackpad when it opens.") }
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
            }
            Section {
                Picker(selection: $preferences.displays) {
                    Text("All displays").tag(IslandPreferences.Displays.all)
                    Text("MacBook only").tag(IslandPreferences.Displays.builtIn)
                } label: { Explained(title: "Show on", detail: "Screens without a notch get a matching island.") }
                Toggle(isOn: $preferences.hidesInFullScreen) {
                    Explained(title: "Hide in full screen", detail: "Stay out of the way of films, games and slides.")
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
                    } label: { Explained(title: "Waiting for permission", detail: "Switch on Ulti Notch under Accessibility.") }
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
            Text("Ulti Notch").font(.title2.bold())
            Text("Version \(AppModel.version)").foregroundStyle(.secondary)
            Text("Free and open source.").foregroundStyle(.secondary)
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
