import Modules
import NotchModuleKit
import ServiceManagement
import Services
import SwiftUI

/// Two short steps: how it works, then what to connect. Everything can wait for Settings.
struct WelcomeView: View {
    let model: AppModel
    let close: () -> Void
    /// `-demoStep 1` opens the second step, for screenshots.
    @State private var step = UserDefaults.standard.integer(forKey: "demoStep")

    var body: some View {
        VStack(spacing: 20) {
            if step == 0 { gestures } else { ConnectStep(model: model) }
            Spacer(minLength: 0)
            Button {
                if step == 0 { return withAnimation { step = 1 } }
                close()
                model.openIsland()
            } label: { Text(step == 0 ? "Continue" : "Try it").frame(maxWidth: .infinity) }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { Circle().fill(.primary.opacity($0 == step ? 0.7 : 0.2)).frame(width: 6, height: 6) }
            }
            .accessibilityLabel("Step \(step + 1) of 2")
        }
        .padding(28)
        .frame(width: 440, height: 560)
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

/// Each row says what you get, then asks macOS only when it's pressed.
private struct ConnectStep: View {
    let model: AppModel
    @AppStorage(MediaModule.lyricsKey) private var lyrics = false
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled

    private static let controls = [HUDModule.descriptor.id, WindowSnapModule.descriptor.id]
    private var calendar: CalendarModule? { model.instance(CalendarModule.descriptor.id) as? CalendarModule }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text("Connect what you use").font(.title.bold())
                Text("All optional. Change any of it later in Settings.").foregroundStyle(.secondary)
            }
            VStack(spacing: 14) {
                if let calendar {
                    row("calendar", .red, "Calendar", "Your next meeting, a countdown and a join button.") {
                        if calendar.hasAccess {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3).accessibilityLabel("Allowed")
                        } else {
                            Button("Allow…") { calendar.requestAccess() }
                        }
                    }
                }
                row("quote.bubble.fill", .pink, "Lyrics", "\(Edition.isAppStore ? "For Spotify and Apple Music" : "For Spotify, Apple Music and others"). Sends the song's name to lrclib.net.") {
                    Toggle("Lyrics", isOn: $lyrics)
                }
                if !Edition.isAppStore {
                    row("speaker.wave.2.fill", .blue, "Volume, brightness and window snapping", "macOS will ask you to allow Accessibility.") {
                        Toggle("Volume, brightness and window snapping", isOn: Binding(
                            get: { Self.controls.allSatisfy(model.isOn) },
                            set: { on in Task { for id in Self.controls { await model.setEnabled(on, id) } } }
                        ))
                    }
                }
                if ClipboardService.access != .allowed {
                    row("doc.on.clipboard.fill", .indigo, "Clipboard history", "Set Paste from Other Apps to Allow for Ulti Notch.") {
                        Button("Allow…") { ClipboardService.openAccessSettings() }
                    }
                }
                row("power", .gray, "Open at login", "So it's always there.") {
                    Toggle("Open at login", isOn: $launchesAtLogin)
                        .onChange(of: launchesAtLogin) { _, on in
                            do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {}
                            launchesAtLogin = SMAppService.mainApp.status == .enabled
                        }
                }
            }
            .toggleStyle(.switch)
            .labelsHidden()
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.5)))
        }
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control()
        }
    }
}
