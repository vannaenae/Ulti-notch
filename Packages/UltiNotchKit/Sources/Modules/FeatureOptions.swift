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
        case PrompterModule.descriptor.id: PrompterOptions()
        case TypewriterModule.descriptor.id: TypewriterOptions(module: module as? TypewriterModule)
        case PartyModule.descriptor.id: PartyOptions(module: module as? PartyModule)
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
    @AppStorage(CalendarModule.hidesNames.key) private var hidesNames = true

    var body: some View {
        Section {
            Picker(selection: $lead) {
                ForEach([2, 5, 10, 15, 30], id: \.self) { Text("\($0) minutes before").tag($0) }
            } label: { Explained(title: "Start the countdown", detail: "Then the time left shows beside the notch.") }
            Toggle(isOn: $hidesNames) { Explained(title: "Hide event names", detail: "Safe when you share your screen: the notch says Busy instead. Click the eye above your events to see the names until it closes.") }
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
    @AppStorage(ClipboardService.agreed.key) private var isOn = false
    @AppStorage(ClipboardService.hours.key) private var hours = ClipboardService.hours.standard
    @AppStorage(ClipboardService.skipsSecrets.key) private var skipsSecrets = true

    var body: some View {
        Section {
            Toggle(isOn: $isOn) { Explained(title: "Keep what I copy", detail: "Text, links and pictures, in this Mac's memory only. Turning this off deletes what was kept.") }
            Picker(selection: $hours) {
                Text("1 hour").tag(1)
                Text("8 hours").tag(8)
                Text("24 hours").tag(24)
                Text("Until UltiNotch quits").tag(0)
            } label: { Explained(title: "Delete after", detail: "Pinned copies stay until you unpin them or quit.") }
            Toggle(isOn: $skipsSecrets) { Explained(title: "Leave out what looks like a password", detail: "Also card numbers and keys. It goes by looks, so it can miss one or skip something harmless. What password managers copy is always left out.") }
            Picker(selection: $limit) {
                ForEach([20, 50, 100, 200], id: \.self) { Text("\($0) copies").tag($0) }
            } label: { Explained(title: "Remember", detail: "Pinned copies don't count, up to \(ClipboardRules.mostPins). Pictures over 20 MB are left out.") }
            if ClipboardService.access != .allowed {
                LabeledContent {
                    Button("Allow…") { ClipboardService.openAccessSettings() }
                } label: { Explained(title: "Clipboard access", detail: ClipboardService.access == .blocked ? "macOS is blocking it, so nothing is saved." : "Allow it to stop macOS asking at every copy.") }
            }
            if let module {
                LabeledContent {
                    Button("Delete All") { module.clear(keepsPinned: false) }.disabled(module.items.isEmpty)
                } label: { Explained(title: "Delete history now", detail: module.items.isEmpty ? "Nothing is kept at the moment." : "\(module.items.count) kept. This deletes them for good, pinned ones too.") }
            }
        }
    }
}

private struct TimerOptions: View {
    @AppStorage(TimerModule.sound.key) private var sound = false

    var body: some View {
        Section("Buttons") {
            ForEach(TimerModule.presets) { MinutesRow(preset: $0) }
        }
        Section {
            Toggle(isOn: $sound) { Explained(title: "Play a soft sound", detail: "When the time is up. Off, only the notch tells you.") }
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
            Stepper(value: $minutes, in: TimerModule.lengths) {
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
    @AppStorage(AgentsModule.overMusic.key) private var overMusic = false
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
            } label: { Explained(title: "Warn me when a plan is nearly used", detail: "One line under the notch, and another if you reach the limit.") }
            Toggle(isOn: $tokens) { Explained(title: "Tokens and cost", detail: "Today's tokens. Click them for each conversation's tokens and cost.") }
            if tokens {
                Picker(selection: $days) {
                    Text("Today").tag(1)
                    Text("Last 7 days").tag(7)
                    Text("Last 30 days").tag(30)
                } label: { Explained(title: "List conversations from", detail: "Costs are what the tokens would be at API prices. A subscription doesn't charge you this.") }
            }
            Toggle(isOn: $announces) { Explained(title: "Say when one is done or has failed", detail: "Once, unless you're looking at its window. Questions always show.") }
            Toggle(isOn: $overMusic) { Explained(title: "Show progress instead of music", detail: "Off keeps the song beside the notch while an agent works. One that's waiting for you always takes its place.") }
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
                    if module.needsUpdate.contains(tool) { Button("Update") { module.setConnected(true, tool) } }
                    Button(isOn ? "Disconnect" : "Connect") { module.setConnected(!isOn, tool) }
                } label: {
                    Explained(title: tool.name, detail: module.needsUpdate.contains(tool) ? "Connected. Update adds the hooks that show each step to ~/\(tool.settingsPath)." : isOn ? "Connected through ~/\(tool.settingsPath)." : "Adds UltiNotch to ~/\(tool.settingsPath) and keeps a copy of the old file.")
                }
            }
        } footer: {
            if let notice = module.notice { Text(notice).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .onAppear { module.refreshTools() }
    }
}

private struct PrompterOptions: View {
    @AppStorage(PrompterModule.speed.key) private var speed = PrompterModule.speed.standard
    @AppStorage(PrompterModule.size.key) private var size = PrompterModule.size.standard
    @AppStorage(PrompterModule.mirrored.key) private var isMirrored = false

    var body: some View {
        Section {
            Stepper(value: $speed, in: Prompter.speeds, step: 10) {
                LabeledContent { Text("\(speed) words a minute").monospacedDigit() } label: { Explained(title: "Speed", detail: "Calm talking is about 130.") }
            }
            Stepper(value: $size, in: PrompterModule.sizes, step: 2) {
                LabeledContent { Text("\(size) pt").monospacedDigit() } label: { Explained(title: "Text size", detail: "Bigger is easier from further away.") }
            }
            Toggle(isOn: $isMirrored) { Explained(title: "Mirror", detail: "For a sheet of glass in front of a camera.") }
        } footer: {
            Text("While it runs, the notch stays open and other news waits. A question or a finished timer shows small, beside the camera.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct TypewriterOptions: View {
    let module: TypewriterModule?
    @AppStorage(TypewriterModule.messageKey) private var message = ""
    @AppStorage(TypewriterModule.speed.key) private var speed = TypewriterModule.speed.standard
    @AppStorage(TypewriterModule.onWake.key) private var onWake = false
    @AppStorage(TypewriterModule.daily.key) private var daily = false
    @AppStorage(TypewriterModule.time.key) private var time = TypewriterModule.time.standard

    var body: some View {
        Section {
            TextField("Message", text: $message, prompt: Text("What should it say?"))
                .onChange(of: message) { _, new in if new.count > TypewriterModule.longest { message = String(new.prefix(TypewriterModule.longest)) } }
            LabeledContent {
                Slider(value: Binding(get: { Double(speed) }, set: { speed = Int($0) }), in: 4...40).frame(width: 160)
            } label: { Explained(title: "Speed", detail: "\(speed) letters a second.") }
            LabeledContent {
                Button("Show") { module?.show() }.disabled(module == nil || message.isEmpty)
            } label: { Explained(title: "Show it now", detail: module?.problem ?? "Up to \(TypewriterModule.longest) letters. Also in the command palette.") }
        }
        Section {
            Toggle(isOn: $onWake) { Explained(title: "When the Mac wakes", detail: "Once it's unlocked.") }
            Toggle(isOn: $daily) { Explained(title: "Every day", detail: "Not if the Mac is asleep then.") }
            if daily {
                DatePicker("At", selection: Binding(
                    get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(time) * 60) },
                    set: { time = Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) }
                ), displayedComponents: .hourAndMinute)
            }
        } header: {
            Text("By itself")
        } footer: {
            Text("Never over a question, a finished timer or anything else you need to see.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct PartyOptions: View {
    let module: PartyModule?
    @AppStorage(PartyModule.onTimer.key) private var onTimer = false
    @AppStorage(PartyModule.onAgent.key) private var onAgent = false
    @AppStorage(PartyModule.sound.key) private var sound = false

    var body: some View {
        Section {
            LabeledContent {
                Button("Celebrate") { module?.celebrate(.asked) }.disabled(module == nil)
            } label: { Explained(title: "Now", detail: "Also in the command palette.") }
            Toggle(isOn: $onTimer) { Explained(title: "When a timer is up", detail: "Behind the notch, so Done stays in view.") }
            if !Edition.isAppStore {
                Toggle(isOn: $onAgent) { Explained(title: "When a coding tool is done", detail: "Not while one is waiting for you, or if it failed.") }
            }
            Toggle(isOn: $sound) { Explained(title: "Play a sound", detail: "Off, it's silent.") }
        } footer: {
            Text("With Reduce Motion on in macOS, the notch glows instead.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
