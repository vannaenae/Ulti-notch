import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Clipboard history: search, pin, click to copy again. Kept in memory only.
@MainActor
@Observable
public final class ClipboardModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.clipboard",
        name: "Clipboard History",
        summary: "Keeps your recent copies in memory, once you say yes. What password managers copy is left out.",
        symbolName: "doc.on.clipboard",
        commands: [
            CommandDescriptor(id: "json", title: "Tidy JSON on the clipboard", keywords: ["format", "pretty", "copy"], symbolName: "curlybraces"),
            CommandDescriptor(id: "plain", title: "Make the clipboard plain text", keywords: ["paste", "formatting", "copy"], symbolName: "textformat"),
            CommandDescriptor(id: "clear", title: "Clear clipboard history", keywords: ["copy", "paste", "history"], symbolName: "trash"),
        ],
        services: [ClipboardService.key.name],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { ClipboardModule() }
    }

    public private(set) var items: [ClipboardService.Item] = []
    public var query = ""
    /// Clear was pressed. There's no undo, so it asks once.
    var isClearing = false
    /// Put the keyboard in the search field the next time the page appears.
    @ObservationIgnored public var startsInSearch = false
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: ClipboardService?
    @ObservationIgnored private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(ClipboardService.key) else { return }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.items)
    }

    public func deactivate() async {
        if let subscription { service?.changes.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
        items = []
    }

    var filtered: [ClipboardService.Item] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let matches = q.isEmpty ? items : items.filter { $0.text?.localizedCaseInsensitiveContains(q) ?? false }
        return matches.filter(\.isPinned) + matches.filter { !$0.isPinned }
    }

    public func copy(_ item: ClipboardService.Item) { service?.copy(item) }
    public func togglePin(_ item: ClipboardService.Item) {
        if service?.togglePin(item) == false { report(false, "", "Too many pins. Unpin something first") }
    }
    public func clear(keepsPinned: Bool = true) {
        service?.clear(keepsPinned: keepsPinned)
        isClearing = false
    }

    public func perform(command id: String) async {
        switch id {
        case "clear":
            clear()
            report(true, items.isEmpty ? "Clipboard history deleted" : "Clipboard history deleted, except your pins", "")
        case "json": report(service?.rewrite(tidyJSON) ?? false, "JSON tidied, ready to paste", "The clipboard isn't valid JSON")
        case "plain": report(service?.rewrite { $0 } ?? false, "Plain text, ready to paste", "No text on the clipboard")
        default: break
        }
    }

    private func report(_ worked: Bool, _ success: String, _ failure: String) {
        let text = worked ? success : failure
        context?.publish(key: "report", content: ActivityContent(
            leading: .symbol("doc.on.clipboard"), trailing: worked ? .symbol("checkmark", tint: .positive) : .symbol("xmark", tint: .warning),
            accessibilityLabel: text, headline: text), priority: .high, lifetime: .transient(seconds: 2.5), requestsPeek: true)
    }

    private func update(_ new: [ClipboardService.Item]) {
        items = new
    }

    public func expandedView() -> AnyView? { AnyView(ClipboardView(module: self)) }
}

struct ClipboardView: View {
    @Bindable var module: ClipboardModule
    @FocusState private var isSearching: Bool
    @AppStorage(ClipboardService.agreed.key) private var hasAgreed = false

    var body: some View {
        if hasAgreed { history } else { ClipboardExplanation { hasAgreed = true } }
    }

    private var confirmation: some View {
        HStack(spacing: 8) {
            Text("Delete for good?").font(.system(size: 12))
            Spacer()
            if module.items.contains(where: \.isPinned) { Button("Keep pinned") { module.clear() }.buttonStyle(PillStyle()) }
            Button("Delete all") { module.clear(keepsPinned: false) }.buttonStyle(PillStyle(tint: .red.opacity(0.7)))
            Button("Cancel") { module.isClearing = false }.buttonStyle(PillStyle())
        }
        .frame(height: 24)
    }

    private var history: some View {
        VStack(spacing: 6) {
            if module.isClearing { confirmation } else { HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    TextField("Search", text: $module.query).textFieldStyle(.plain).font(.system(size: 12))
                        .focused($isSearching)
                        .onSubmit { if let first = module.filtered.first { module.copy(first) } }
                }
                .padding(.horizontal, 10)
                .frame(height: 23)
                .background(Capsule().fill(.white.opacity(0.09)))
                if !module.items.isEmpty { Button("Clear") { module.isClearing = true }.buttonStyle(PillStyle()) }
            } }
            if ClipboardService.access == .blocked {
                VStack(spacing: 8) {
                    Text("macOS is blocking UltiNotch from seeing what you copy").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    Button("Allow in System Settings") { ClipboardService.openAccessSettings() }.buttonStyle(PillStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if module.filtered.isEmpty {
                Text(module.items.isEmpty ? "Copy something and it appears here" : "No matches")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(module.filtered.enumerated()), id: \.element.id) { place, item in
                            ClipboardCard(item: item, module: module).accessibilityIdentifier("clipboard.card.\(place)")
                        }
                    }
                }
            }
        }
        .onAppear {
            isSearching = module.startsInSearch
            module.startsInSearch = false
        }
        .onDisappear { module.isClearing = false }
    }
}

/// Shown instead of the history until the user says yes. Nothing is kept before that.
private struct ClipboardExplanation: View {
    let onAgree: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Keep what you copy?").font(.system(size: 13, weight: .semibold))
                Text("""
                Your recent text, links and pictures would show here, to use again. They stay in this Mac's memory: never on disk, never sent anywhere. \
                They go after \(ClipboardService.hours.value == 0 ? "you quit" : "\(ClipboardService.hours.value) hours"), when you clear them, or when UltiNotch quits. What password managers copy is left out. \
                Turn it off any time in Settings, under Clipboard History.
                """)
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 6) {
                Button("Keep my copies", action: onAgree).buttonStyle(PillStyle(tint: .islandAccent))
                Text("Until then\nnothing is kept").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center)
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One copied item as a card. Click copies it again.
struct ClipboardCard: View {
    let item: ClipboardService.Item
    let module: ClipboardModule
    @State private var isHovering = false
    @State private var wasCopied = false
    /// Kept, or the picture would be decoded again each time the pointer crosses the card.
    @State private var image: Image?

    var body: some View {
        preview
            .frame(width: 104, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(isHovering ? 0.14 : 0.07)))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isHovering || item.isPinned {
                    IslandButton(item.isPinned ? "pin.fill" : "pin", label: item.isPinned ? "Unpin" : "Pin", size: 12) { module.togglePin(item) }
                }
            }
            .overlay {
                if wasCopied {
                    Label("Copied", systemImage: "checkmark").font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.8)))
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .onTapGesture {
                module.copy(item)
                withAnimation(.easeOut(duration: 0.12)) { wasCopied = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    withAnimation { wasCopied = false }
                }
            }
            .onDrag { ClipboardService.dragged(item) }
            .help("Click to copy, or drag it out")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.text.map { String($0.prefix(100)) } ?? "Picture")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { module.copy(item) }
            .accessibilityAction(named: item.isPinned ? "Unpin" : "Pin") { module.togglePin(item) }
    }

    @ViewBuilder
    private var preview: some View {
        switch item.kind {
        case .image:
            Color.clear
                .overlay(alignment: .top) {
                    if let image { image.resizable().scaledToFill().frame(width: 104) }
                }
                .task { if image == nil, let data = item.imageData { image = await ClipboardService.thumbnail(data) } }
        case .color:
            VStack(alignment: .leading, spacing: 0) {
                Color(hex: item.text ?? "") ?? .clear
                Text(item.text ?? "").font(.system(size: 11, design: .monospaced)).padding(5)
            }
        case .link:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "link").font(.system(size: 12, weight: .semibold)).foregroundStyle(.blue)
                Text(item.text ?? "").font(.system(size: 10.5)).lineLimit(2)
            }
            .padding(8)
        case .text:
            Text((item.text ?? "").prefix(300)).font(.system(size: 10.5)).lineLimit(4).padding(8)
        }
    }
}

extension Color {
    /// "#RGB", "#RRGGBB" or "#RRGGBBAA".
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("#") else { return nil }
        s.removeFirst()
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        if s.count == 6 { s += "FF" }
        guard s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((v >> 24) & 0xFF) / 255,
            green: Double((v >> 16) & 0xFF) / 255,
            blue: Double((v >> 8) & 0xFF) / 255,
            opacity: Double(v & 0xFF) / 255
        )
    }
}
