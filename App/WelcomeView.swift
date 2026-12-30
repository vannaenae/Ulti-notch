import Modules
import NotchModuleKit
import Services
import SwiftUI

/// Three short steps: how it works, what to connect, and what to try first. Everything can wait for Settings.
struct WelcomeView: View {
    let model: AppModel
    let close: () -> Void
    /// `-demoStep 1` opens the second step, for screenshots.
    @State private var step = UserDefaults.standard.integer(forKey: "demoStep")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            switch step {
            case 0: gestures
            case 1: ConnectStep(model: model)
            default: TryStep(model: model)
            }
            Spacer(minLength: 0)
            Button {
                if step < 2 { return withAnimation(reduceMotion ? nil : .default) { step += 1 } }
                close()
                model.openIsland()
            } label: { Text(step < 2 ? "Continue" : "Open the notch").frame(maxWidth: .infinity) }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { Circle().fill(.primary.opacity($0 == step ? 0.7 : 0.2)).frame(width: 6, height: 6) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of 3")
        }
        .padding(28)
        .frame(width: 480, height: 680)
    }

    private var gestures: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text("Your notch does things now").font(.title.bold())
            }
            VStack(alignment: .leading, spacing: 18) {
                tip("cursorarrow.motionlines", "Point at the notch", "It opens. Move away and it closes.")
                tip("tray.and.arrow.down.fill", "Drag a file to it", "It holds the file until you need it.")
                tip("keyboard", "Press \(model.shortcuts.shortcuts[.palette]?.label ?? "⌥Space")", "Type what you want to do.")
                tip("hand.draw.fill", "Swipe with two fingers", "Left and right to change page.")
            }
        }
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

/// Three things that work on this Mac now, going by what's switched on and allowed.
private struct TryStep: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Text("Three things to try").font(.title.bold())
                Text("The rest is in Settings when you want it.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 20) {
                ForEach(model.firstThings) { thing in
                    HStack(spacing: 14) {
                        Image(systemName: thing.symbol).font(.title2).foregroundStyle(Color.accentColor).frame(width: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(thing.title).fontWeight(.semibold)
                            Text(thing.detail).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.top, 40)
    }
}

/// Each row says why, and what happens without it. macOS only asks once its button is pressed.
private struct ConnectStep: View {
    let model: AppModel
    @AppStorage(MediaModule.lyricsKey) private var lyrics = false

    private static let controls = [HUDModule.descriptor.id, WindowSnapModule.descriptor.id]
    private var calendar: CalendarModule? { model.instance(CalendarModule.descriptor.id) as? CalendarModule }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("Connect what you use").font(.title.bold())
                Text("Skip any of it. You can change your mind in Settings.").foregroundStyle(.secondary)
            }
            VStack(spacing: 13) {
                if let calendar {
                    row("calendar", .red, "Calendar", "Shows your next meeting with a join button. Nothing leaves this Mac.",
                        without: calendar.wasDenied ? "You said no before. It's switched on in System Settings." : "The calendar page stays empty.") {
                        if calendar.hasAccess {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3).accessibilityLabel("Allowed")
                        } else {
                            Button("Allow…") { calendar.requestAccess() }
                        }
                    }
                }
                if !Edition.isAppStore {
                    row("speaker.wave.2.fill", .blue, "Volume, brightness and window snapping", "Needs Accessibility, macOS's permission to catch those keys and move windows. It isn't used for anything else.",
                        without: "You get macOS's own volume display, and windows stay where they are.") {
                        Toggle("Volume, brightness and window snapping", isOn: Binding(
                            get: { Self.controls.allSatisfy(model.isOn) },
                            set: { on in Task { for id in Self.controls { await model.setEnabled(on, id) } } }
                        ))
                    }
                    row("quote.bubble.fill", .pink, "Lyrics", "Sends the song's title, artist, album and length to lrclib.net, a free service.", without: "Music works, without the words.") {
                        Toggle("Lyrics", isOn: $lyrics)
                    }
                }
                if ClipboardService.access != .allowed {
                    row("doc.on.clipboard.fill", .indigo, "Clipboard history", "Set Paste from Other Apps to Allow, or macOS asks again and again. Nothing is kept until you say yes on its page.",
                        without: "No clipboard history. Copy and paste work as always.") {
                        Button("Allow…") { ClipboardService.openAccessSettings() }
                    }
                }
                HStack(spacing: 12) {
                    icon("power", .gray)
                    LoginSwitch(detail: "Without it, open UltiNotch yourself after a restart.", isWide: true)
                }
            }
            .toggleStyle(.switch)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.5)))
            Text("Reminders, the camera and the control of a music app ask when you first use them. Everything else works if you say no.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func icon(_ symbol: String, _ tint: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ detail: String, without: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            icon(symbol, tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                Text("If not: \(without)").font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control().labelsHidden()
        }
    }
}
