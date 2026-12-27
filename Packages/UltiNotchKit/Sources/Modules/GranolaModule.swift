import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Meeting notes from Granola, a glance away during the next call.
@MainActor
@Observable
public final class GranolaModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.granola",
        name: "Granola Notes",
        summary: "Read your Granola meeting notes in the notch, and start a new one. Connects to your Granola account.",
        symbolName: "note.text",
        surfaces: [.expanded],
        services: [GranolaService.key.name],
        usesNetwork: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { GranolaModule() }
    }

    enum Phase: Equatable { case signedOut, signingIn, loading, ready }

    var phase = Phase.signedOut
    var meetings: [MeetingNote] = []
    var selected: String?
    var notes: [String: [NoteLine]] = [:]
    var problem: String?
    @ObservationIgnored private var service: GranolaService?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var loadedAt = Date.distantPast

    public init() {}

    public func activate(context: ModuleContext) async throws {
        service = context.acquire(GranolaService.key)
        phase = service?.isSignedIn == true ? .loading : .signedOut
    }

    public func deactivate() async {
        service = nil
        forget()
    }

    public func expandedView() -> AnyView? { AnyView(GranolaView(module: self)) }

    func signIn() async {
        guard let service else { return }
        attempt += 1
        let mine = attempt
        phase = .signingIn
        problem = nil
        do {
            try await service.signIn()
            phase = .loading
            await load(force: true)
        } catch { if mine == attempt { fail(error) } }
    }

    func signOut() {
        service?.signOut()
        forget()
    }

    /// Runs when the page opens. Asks Granola again only if the list is older than two minutes.
    func load(force: Bool = false) async {
        guard let service, service.isSignedIn, phase != .signingIn else { return }
        guard force || Date().timeIntervalSince(loadedAt) > 120 else { return await loadNotes() }
        do {
            meetings = try await service.meetings()
            // Not before: if the page is closed and opened again meanwhile, that asks anew.
            loadedAt = Date()
            notes = [:]
            problem = nil
            phase = .ready
            if selected == nil || !meetings.contains(where: { $0.id == selected }) { selected = meetings.first?.id }
            await loadNotes()
        } catch { fail(error) }
    }

    func loadNotes() async {
        guard let service, let id = selected, notes[id] == nil else { return }
        do {
            notes[id] = try await service.notes(for: id)
            problem = nil
        } catch { fail(error) }
    }

    func startNote() {
        if !GranolaService.startNote() { problem = "Install the Granola app to record." }
    }

    private func fail(_ error: any Error) {
        loadedAt = .distantPast
        phase = service?.isSignedIn == true ? .ready : .signedOut
        switch error {
        case GranolaService.Failure.cancelled: problem = nil
        // Closing the page stops a request. Opening it again asks again.
        case is CancellationError, URLError.cancelled:
            problem = nil
            if phase == .ready, meetings.isEmpty { phase = .loading }
        case GranolaService.Failure.signedOut: problem = "Please sign in again."
        case GranolaService.Failure.server(let message): problem = String(message.prefix(80))
        default: problem = "Couldn’t reach Granola."
        }
    }

    private func forget() {
        phase = .signedOut
        meetings = []
        notes = [:]
        selected = nil
        problem = nil
        loadedAt = .distantPast
    }
}

struct GranolaView: View {
    @Bindable var module: GranolaModule

    var body: some View {
        Group {
            switch module.phase {
            case .signedOut, .signingIn: signIn
            case .loading: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready: reader
            }
        }
        .foregroundStyle(.white)
        .task { await module.load() }
    }

    private var signIn: some View {
        VStack(spacing: 8) {
            Text(module.phase == .signingIn ? "Finish signing in, in your browser" : "Your meeting notes, right here").font(.system(size: 13, weight: .semibold))
            if let problem = module.problem { Text(problem).font(.system(size: 11)).foregroundStyle(.orange) }
            // Pressing it again restarts a sign-in whose browser tab was closed.
            Button(module.phase == .signingIn ? "Start again" : "Sign in to Granola") { Task { await module.signIn() } }
                .buttonStyle(.borderedProminent).controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Button { module.startNote() } label: {
                    Label("New note", systemImage: "record.circle").font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .help("Start a new note in Granola")
                .contextMenu { Button("Sign out of Granola") { module.signOut() } }
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 1) { ForEach(module.meetings) { row($0) } }
                }
            }
            .frame(width: 142)
            Divider().overlay(.white.opacity(0.15))
            notes.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ meeting: MeetingNote) -> some View {
        Button {
            module.selected = meeting.id
            Task { await module.loadNotes() }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(meeting.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                if let date = meeting.date {
                    Text(date, format: .dateTime.weekday().day().month().hour().minute()).font(.system(size: 9)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(module.selected == meeting.id ? 0.14 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var notes: some View {
        if let problem = module.problem {
            VStack(alignment: .leading, spacing: 6) {
                Text(problem).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                Button("Try again") { Task { await module.load(force: true) } }.controlSize(.small)
            }
        } else if module.meetings.isEmpty {
            Text("No meetings in the last 30 days.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
        } else if let id = module.selected, let lines = module.notes[id] {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if lines.isEmpty { Text("No summary yet.").foregroundStyle(.white.opacity(0.6)) }
                    ForEach(Array(lines.enumerated()), id: \.offset) { NoteLineView(line: $0.element) }
                }
                .font(.system(size: 11))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(id)
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct NoteLineView: View {
    let line: NoteLine

    var body: some View {
        switch line.kind {
        case .heading: Text(line.text).font(.system(size: 12, weight: .semibold)).padding(.top, 3)
        case .text: Text(line.text).foregroundStyle(.white.opacity(0.75))
        case .bullet(let level):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("•").foregroundStyle(.white.opacity(0.5))
                Text(line.text).foregroundStyle(.white.opacity(0.85))
            }
            .padding(.leading, CGFloat(level) * 10)
        }
    }
}
