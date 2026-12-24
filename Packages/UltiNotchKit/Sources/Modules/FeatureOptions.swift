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
        case MediaModule.descriptor.id: MediaOptions(module: module as? MediaModule)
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
    let module: MediaModule?
    @AppStorage(MediaModule.announceKey) private var announces = false
    @AppStorage(MediaModule.lyricsKey) private var lyrics = false

    var body: some View {
        Section {
            Toggle(isOn: $announces) { Explained(title: "Announce new songs", detail: "Shows the title under the notch for a moment when the song changes.") }
            if !Edition.isAppStore {
                Toggle(isOn: $lyrics) { Explained(title: "Lyrics", detail: "For any music app. Sends the song's title, artist, album and length to lrclib.net to find them.") }
            }
        }
        if let module, !Edition.isAppStore { SpotifyOptions(module: module) }
    }
}

/// Liking a song needs the user's own Spotify developer app: Spotify allows an app like this
/// five people, so one shared ID couldn't work for everybody.
private struct SpotifyOptions: View {
    let module: MediaModule
    @AppStorage(SpotifyService.clientIDKey) private var clientID = ""

    var body: some View {
        Section {
            if module.isSpotifyConnected {
                LabeledContent {
                    Button("Disconnect") { module.disconnectSpotify() }
                } label: { Explained(title: "Spotify is connected", detail: "The heart beside a song adds it to your Liked Songs.") }
            } else {
                LabeledContent {
                    Button("Open Dashboard") { if let url = URL(string: "https://developer.spotify.com/dashboard") { NSWorkspace.shared.open(url) } }
                } label: { Explained(title: "1. Create a Spotify app", detail: "Needs Spotify Premium. Any name works. Choose Web API.") }
                LabeledContent {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(SpotifyService.redirect, forType: .string)
                    }
                } label: { Explained(title: "2. Add this redirect URI", detail: SpotifyService.redirect) }
                LabeledContent {
                    Button("Connect") { module.connectSpotify(clientID: clientID) }.disabled(clientID.isEmpty)
                } label: {
                    TextField("3. Client ID", text: $clientID, prompt: Text("Paste the client ID")).labelsHidden()
                }
            }
        } header: {
            Text("Like songs on Spotify")
        } footer: {
            Text(module.spotifyProblem ?? "You sign in on Spotify's own page. UltiNotch can only see and change your saved music.").font(.caption).foregroundStyle(.secondary)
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
                } label: { Explained(title: "Calendar access", detail: "UltiNotch can't see your events yet.") }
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
                    Explained(title: tool.name, detail: isOn ? "Connected through ~/\(tool.settingsPath)." : "Adds UltiNotch to ~/\(tool.settingsPath) and keeps a copy of the old file.")
                }
            }
            if module.offersUsage {
                LabeledContent {
                    Button("Show Usage") { module.setConnected(true, .claude) }
                } label: { Explained(title: "Claude usage", detail: "How much of your 5-hour and weekly limits is used. Uses Claude Code's status line; if you have your own, it keeps working.") }
            } else if module.tools[.claude] == true, module.usage?.current() == nil {
                Text("Claude usage appears after your next message in Claude Code in a terminal. Needs a Claude Pro or Max plan.").font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            if let notice = module.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear { module.refreshTools() }
    }
}
