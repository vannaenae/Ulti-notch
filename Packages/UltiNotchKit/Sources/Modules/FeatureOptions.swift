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
        case ControlsModule.descriptor.id: ControlOptions()
        case BatteryModule.descriptor.id: BatteryOptions()
        case AgentsModule.descriptor.id: AgentOptions(module: module as? AgentsModule)
        case DownloadsModule.descriptor.id: DownloadOptions(module: module as? DownloadsModule)
        case HUDModule.descriptor.id: HUDOptions()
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
            Text(module.spotifyProblem ?? "You sign in on Spotify's own page. UltiNotch can only see and change your saved music.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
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
        if let module, !module.calendars.isEmpty {
            Section {
                ForEach(module.calendars) { calendar in
                    Toggle(isOn: Binding(get: { calendar.isShown }, set: { module.setShown($0, calendar) })) {
                        Explained(title: calendar.name, detail: calendar.account)
                    }
                }
            } header: {
                Text("Calendars to show")
            } footer: {
                Text("Meetings you declined never show.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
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

private struct HUDOptions: View {
    @AppStorage(HUDModule.shownFor.key) private var shownFor = HUDModule.shownFor.standard

    var body: some View {
        Section {
            Picker(selection: $shownFor) {
                Text("Short").tag(8)
                Text("Normal").tag(14)
                Text("Long").tag(30)
            } label: { Explained(title: "Stays for", detail: "After the last key press.") }
        }
    }
}

private struct DownloadOptions: View {
    let module: DownloadsModule?
    @AppStorage(DownloadsModule.announceKey) private var announces = true
    @AppStorage(DownloadsModule.limit.key) private var limit = DownloadsModule.limit.standard

    var body: some View {
        Section {
            Toggle(isOn: $announces) { Explained(title: "Say when one is done", detail: "Shows its name under the notch for a moment.") }
            Picker(selection: $limit) {
                ForEach([10, 20, 50, 100], id: \.self) { Text("\($0) downloads").tag($0) }
            } label: { Explained(title: "Remember", detail: "Finished downloads, listed on their own tab. Only names and places, on this Mac.") }
            if let module {
                LabeledContent {
                    Button("Clear") { module.clear() }.disabled(module.finished.isEmpty)
                } label: { Explained(title: "Clear the list", detail: "The files stay where they are.") }
            }
        }
    }
}

private struct AgentOptions: View {
    let module: AgentsModule?
    @AppStorage(AgentsModule.namesKey) private var names = true
    @AppStorage(AgentsModule.limitsKey) private var limits = true
    @AppStorage(AgentsModule.tokensKey) private var tokens = true
    @AppStorage(AgentsModule.announceKey) private var announces = true
    @AppStorage(AgentsModule.warnAt.key) private var warnAt = AgentsModule.warnAt.standard
    @AppStorage(AgentsModule.days.key) private var days = AgentsModule.days.standard

    var body: some View {
        if let module { AgentConnections(module: module) }
        Section {
            Toggle(isOn: $names) { Explained(title: "Conversation names", detail: "Off shows the folder it works in. So does a conversation without a name.") }
            Toggle(isOn: $limits) { Explained(title: "Plan limits", detail: "How much of your Claude and Codex plans is used, and when that starts over.") }
            Picker(selection: $warnAt) {
                Text("Off").tag(0)
                ForEach([75, 80, 90, 95], id: \.self) { Text("\($0)%").tag($0) }
            } label: { Explained(title: "Warn me when a plan is nearly used", detail: "Under the notch, once until it starts over, and again if you reach the limit.") }
            Toggle(isOn: $tokens) { Explained(title: "Tokens and cost", detail: "Today's tokens. Click them for each conversation's tokens and cost.") }
            if tokens {
                Picker(selection: $days) {
                    Text("Today").tag(1)
                    Text("Last 7 days").tag(7)
                    Text("Last 30 days").tag(30)
                } label: { Explained(title: "List conversations from", detail: "Costs are what the tokens would be at API prices. A subscription doesn't charge you this.") }
            }
            Toggle(isOn: $announces) { Explained(title: "Say when one is done", detail: "Unless you're looking at its window. Questions always show.") }
        } header: {
            Text("Show")
        } footer: {
            Text("Names and numbers come from the history Claude Code and Codex keep on this Mac. They stay here, and what was said is never kept. UltiNotch never sees your login.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct AgentConnections: View {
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
        } footer: {
            if let notice = module.notice { Text(notice).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .onAppear { module.refreshTools() }
    }
}
