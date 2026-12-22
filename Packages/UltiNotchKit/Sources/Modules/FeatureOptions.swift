import NotchModuleKit
import Services
import SwiftUI

/// A feature's own choices, for its page in Settings. Works while the feature is off, so
/// choices are saved settings; `module` is the running feature, for buttons that need it.
public struct FeatureOptions: View {
    let id: ModuleID
    let module: AnyObject?

    public init(id: ModuleID, module: AnyObject?) {
        self.id = id
        self.module = module
    }

    public var body: some View {
        switch id {
        case MediaModule.descriptor.id: MediaOptions()
        case CalendarModule.descriptor.id: CalendarOptions(module: module as? CalendarModule)
        case ClipboardModule.descriptor.id: ClipboardOptions(module: module as? ClipboardModule)
        case TimerModule.descriptor.id: TimerOptions()
        case BatteryModule.descriptor.id: BatteryOptions()
        case AgentsModule.descriptor.id: if let module = module as? AgentsModule { AgentOptions(module: module) }
        default: EmptyView()
        }
    }
}

/// Every setting explains itself in one line.
public struct Explained: View {
    let title: String
    let detail: String

    public init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MediaOptions: View {
    @AppStorage(MediaModule.announceKey) private var announces = false
    @AppStorage(MediaModule.lyricsKey) private var lyrics = false

    var body: some View {
        Section {
            Toggle(isOn: $announces) { Explained(title: "Announce new songs", detail: "Shows the title under the notch for a moment when the song changes.") }
            Toggle(isOn: $lyrics) { Explained(title: "Lyrics", detail: "For any music app. Sends the song's title, artist, album and length to lrclib.net to find them.") }
        }
    }
}

private struct CalendarOptions: View {
    let module: CalendarModule?
    @AppStorage(CalendarModule.lead.key) private var lead = CalendarModule.lead.standard

    var body: some View {
        Section {
            Picker(selection: $lead) {
                ForEach([2, 5, 10, 15, 30], id: \.self) { Text("\($0) minutes before").tag($0) }
            } label: { Explained(title: "Start the countdown", detail: "Then the time left shows beside the notch.") }
            if let module, !module.hasAccess {
                LabeledContent {
                    Button("Allow…") { module.requestAccess() }
                } label: { Explained(title: "Calendar access", detail: "Ulti Notch can't see your events yet.") }
            }
        }
    }
}

private struct ClipboardOptions: View {
    let module: ClipboardModule?
    @AppStorage(ClipboardService.limit.key) private var limit = ClipboardService.limit.standard

    var body: some View {
        Section {
            Picker(selection: $limit) {
                ForEach([20, 50, 100, 200], id: \.self) { Text("\($0) copies").tag($0) }
            } label: { Explained(title: "Remember", detail: "Pinned copies don't count. Everything is forgotten when you quit.") }
            if ClipboardService.access != .allowed {
                LabeledContent {
                    Button("Allow…") { ClipboardService.openAccessSettings() }
                } label: { Explained(title: "Clipboard access", detail: ClipboardService.access == .blocked ? "macOS is blocking it, so nothing is saved." : "Allow it to stop macOS asking at every copy.") }
            }
            if let module {
                LabeledContent {
                    Button("Clear") { Task { await module.perform(command: "clear") } }
                } label: { Explained(title: "Clear history", detail: "Keeps the ones you pinned.") }
            }
        }
    }
}

private struct TimerOptions: View {
    @AppStorage(TimerModule.soundKey) private var sound = true

    var body: some View {
        Section("Buttons") {
            ForEach(TimerModule.presets) { MinutesRow(preset: $0) }
        }
        Section {
            Toggle(isOn: $sound) { Explained(title: "Play a sound", detail: "When the time is up.") }
        }
    }

    private struct MinutesRow: View {
        let preset: TimerModule.Preset
        @AppStorage private var minutes: Int

        init(preset: TimerModule.Preset) {
            self.preset = preset
            _minutes = AppStorage(wrappedValue: preset.minutes.standard, preset.minutes.key)
        }

        var body: some View {
            Stepper(value: $minutes, in: 1...180) {
                LabeledContent { Text("\(minutes) min").monospacedDigit() } label: { Label(preset.name, systemImage: preset.symbol) }
            }
        }
    }
}

private struct BatteryOptions: View {
    @AppStorage(BatteryModule.low.key) private var low = BatteryModule.low.standard

    var body: some View {
        Section {
            Picker(selection: $low) {
                ForEach([10, 20, 30, 40], id: \.self) { Text("\($0)%").tag($0) }
            } label: { Explained(title: "Low battery warning", detail: "Stays beside the notch below this, until you plug in.") }
        }
    }
}

private struct AgentOptions: View {
    let module: AgentsModule

    var body: some View {
        Section {
            if module.tools.isEmpty { Text("Install Claude Code or Codex, then connect it here.").foregroundStyle(.secondary) }
            ForEach(AgentTool.allCases.filter { module.tools[$0] != nil }, id: \.self) { tool in
                let isOn = module.tools[tool] == true
                LabeledContent {
                    Button(isOn ? "Disconnect" : "Connect") { module.setConnected(!isOn, tool) }
                } label: {
                    Explained(title: tool.name, detail: isOn ? "Connected through ~/\(tool.settingsPath)." : "Adds Ulti Notch to ~/\(tool.settingsPath) and keeps a copy of the old file.")
                }
            }
        } footer: {
            if let notice = module.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear { module.refreshTools() }
    }
}
