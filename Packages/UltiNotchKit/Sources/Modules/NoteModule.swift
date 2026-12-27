import AppKit
import NotchModuleKit
import Observation
import SwiftUI

/// One plain note that's always there, kept in a text file.
@MainActor
@Observable
public final class NoteModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.note",
        name: "Quick Note",
        summary: "One note that's always there. Saved as you type, in a plain text file on this Mac.",
        symbolName: "square.and.pencil",
        surfaces: [.shelfWidget],
        commands: [CommandDescriptor(id: "open", title: "Open my note", keywords: ["write", "jot", "memo"], symbolName: "square.and.pencil")],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { NoteModule() }
    }

    public var text = "" { didSet { if text != oldValue { saveSoon() } } }
    /// What Clear took away, until something else is cleared.
    private(set) var cleared: String?
    /// Put the keyboard in the note the next time the page appears.
    @ObservationIgnored var startsWriting = false
    /// Opens the page, or closes it if it's open. Set by the app.
    @ObservationIgnored public var openPage: (@MainActor () -> Void)?
    /// Not in UserDefaults: every write there wakes each SettingsObserver.
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var saved = ""
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?

    public init(file: URL = .applicationSupportDirectory.appending(path: "Ulti Notch/note.txt")) { self.file = file }

    public func activate(context: ModuleContext) async throws {
        load()
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    public func deactivate() async {
        save()
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        openPage = nil
    }

    public func perform(command id: String) async {
        guard id == "open" else { return }
        startsWriting = true
        openPage?()
    }

    func load() {
        saved = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        text = saved
    }

    private func saveSoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        pending?.cancel()
        guard text != saved else { return }
        // If it fails, for example on a full disk, the next change tries again.
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
            saved = text
        } catch {}
    }

    func clear() {
        guard !text.isEmpty else { return }
        cleared = text
        text = ""
    }

    func undoClear() {
        guard let cleared else { return }
        text = cleared
        self.cleared = nil
    }

    public func shelfWidgetView() -> AnyView? { AnyView(NoteView(module: self)) }
}

struct NoteView: View {
    @Bindable var module: NoteModule
    @FocusState private var isWriting: Bool
    @State private var wasCopied = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            TextEditor(text: $module.text)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .focused($isWriting)
                .accessibilityLabel("Quick note")
                .overlay(alignment: .topLeading) {
                    if module.text.isEmpty {
                        // Five points in, where the editor starts its own text.
                        Text("Jot something down").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                            .padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .padding(EdgeInsets(top: 6, leading: 3, bottom: 6, trailing: 3))
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.07)))
            // Buttons rather than a right-click: that opens macOS's own text menu here.
            VStack(spacing: 2) {
                if !module.text.isEmpty {
                    IslandButton(wasCopied ? "checkmark" : "doc.on.doc", label: "Copy all", size: 10) { copy() }
                    IslandButton("trash", label: "Clear", size: 10) { module.clear() }
                } else if module.cleared != nil {
                    IslandButton("arrow.uturn.backward", label: "Undo clear", size: 10) { module.undoClear() }
                }
            }
            .frame(width: 21)
            .foregroundStyle(.white.opacity(0.6))
        }
        .task {
            guard module.startsWriting else { return }
            module.startsWriting = false
            isWriting = true
            // Again, in case the editor wasn't in the window yet: SwiftUI then sets it back to false.
            try? await Task.sleep(for: .milliseconds(100))
            isWriting = true
        }
        .onDisappear {
            module.startsWriting = false
            module.save()
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(module.text, forType: .string)
        wasCopied = true
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            wasCopied = false
        }
    }
}

/// The page the note and the reminders share. Either fills it when the other is off.
public struct NotesView: View {
    let note: NoteModule?
    let reminders: RemindersModule?

    public init(note: NoteModule?, reminders: RemindersModule?) {
        self.note = note
        self.reminders = reminders
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let note { NoteView(module: note).frame(maxWidth: .infinity) }
            if note != nil && reminders != nil { Divider().overlay(.white.opacity(0.08)) }
            if let reminders { RemindersView(module: reminders).frame(maxWidth: .infinity) }
        }
        .frame(maxHeight: .infinity)
    }
}
