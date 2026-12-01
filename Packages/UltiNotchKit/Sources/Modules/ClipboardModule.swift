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
        summary: "Keeps your last 50 copies in memory. Passwords are never saved.",
        symbolName: "doc.on.clipboard",
        surfaces: [.expanded],
        commands: [
            CommandDescriptor(id: "clear", title: "Clear clipboard history", keywords: ["copy", "paste", "history"], symbolName: "trash"),
        ],
        services: [ClipboardService.key.name],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { ClipboardModule() }
    }

    public private(set) var items: [ClipboardService.Item] = []
    public private(set) var canUndo = false
    public var query = ""
    @ObservationIgnored private var service: ClipboardService?
    @ObservationIgnored private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        guard let service = context.acquire(ClipboardService.key) else { return }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.items)
    }

    public func deactivate() async {
        if let subscription { service?.changes.unsubscribe(subscription) }
        subscription = nil
        service = nil
        items = []
    }

    var filtered: [ClipboardService.Item] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let matches = q.isEmpty ? items : items.filter { $0.text?.localizedCaseInsensitiveContains(q) ?? false }
        return matches.filter(\.isPinned) + matches.filter { !$0.isPinned }
    }

    public func copy(_ item: ClipboardService.Item) { service?.copy(item) }
    public func togglePin(_ item: ClipboardService.Item) { service?.togglePin(item) }
    public func clear() { service?.clear() }
    public func undo() { service?.undo() }

    public func perform(command id: String) async {
        if id == "clear" { clear() }
    }

    private func update(_ new: [ClipboardService.Item]) {
        items = new
        canUndo = service?.canUndo ?? false
    }

    public func expandedView() -> AnyView? { AnyView(ClipboardView(module: self)) }
}

struct ClipboardView: View {
    @Bindable var module: ClipboardModule

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clipboard", text: $module.query)
                    .textFieldStyle(.plain)
                if module.canUndo { Button("Undo") { module.undo() }.buttonStyle(.plain).font(.caption) }
                Button("Clear") { module.clear() }.buttonStyle(.plain).font(.caption)
            }
            if module.filtered.isEmpty {
                Text(module.items.isEmpty ? "Copy something and it appears here" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(module.filtered) { item in
                            ClipboardRow(item: item, module: module)
                        }
                    }
                }
            }
        }
    }
}

struct ClipboardRow: View {
    let item: ClipboardService.Item
    let module: ClipboardModule

    var body: some View {
        HStack(spacing: 8) {
            preview
            Spacer(minLength: 4)
            Button { module.togglePin(item) } label: {
                Image(systemName: item.isPinned ? "pin.fill" : "pin").font(.caption)
            }
            .buttonStyle(.plain)
            .help(item.isPinned ? "Unpin" : "Pin")
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { module.copy(item) }
        .help("Click to copy")
    }

    @ViewBuilder
    private var preview: some View {
        switch item.kind {
        case .image:
            if let data = item.imageData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().frame(height: 28)
            }
        case .color:
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: item.text ?? "") ?? .clear).frame(width: 14, height: 14)
                Text(item.text ?? "").font(.callout.monospaced())
            }
        case .link:
            Label(item.text ?? "", systemImage: "link").lineLimit(1).font(.callout)
        case .text:
            Text(item.text ?? "").lineLimit(1).font(.callout)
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
