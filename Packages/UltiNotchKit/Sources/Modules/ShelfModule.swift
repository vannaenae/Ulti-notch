import NotchModuleKit
import Observation
import Services
import SwiftUI

/// File tray: drop files on the notch, drag them out later. Right-click a file for actions.
@MainActor
@Observable
public final class ShelfModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.shelf",
        name: "File Tray",
        summary: "Drop files on the notch to hold them. Drag them out when you need them.",
        symbolName: "tray.full",
        surfaces: [.compact, .expanded],
        commands: [
            CommandDescriptor(id: "clear", title: "Clear file tray", keywords: ["shelf", "files", "empty"], symbolName: "trash"),
        ],
        services: [ShelfStore.key.name],
        defaultPriority: .background,
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { ShelfModule() }
    }

    public private(set) var items: [URL] = []
    public private(set) var canUndo = false
    public private(set) var status: String?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var store: ShelfStore?
    @ObservationIgnored private var subscription: Int?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let store = context.acquire(ShelfStore.key) else { return }
        self.store = store
        subscription = store.changes.subscribe { [weak self] in self?.update($0) }
        update(store.items)
    }

    public func deactivate() async {
        if let subscription { store?.changes.unsubscribe(subscription) }
        subscription = nil
        store = nil
        context = nil
    }

    public func add(_ urls: [URL]) { store?.add(urls) }
    public func remove(_ url: URL) { store?.remove(url) }
    public func clear() { store?.clear() }
    public func undo() { store?.undo() }

    public func compress(_ url: URL) async {
        status = "Compressing…"
        do {
            let zip = try await FileActions.compress(url)
            store?.add([zip])
            status = nil
        } catch {
            status = "Couldn't compress \(url.lastPathComponent)"
        }
    }

    public func perform(command id: String) async {
        if id == "clear" { clear() }
    }

    private func update(_ urls: [URL]) {
        items = urls
        canUndo = store?.canUndo ?? false
        guard let context else { return }
        if urls.isEmpty {
            context.withdraw(key: "tray")
        } else {
            // Ambient: only shows when nothing more important is happening.
            context.publish(
                key: "tray",
                content: ActivityContent(
                    leading: .symbol("tray.full"),
                    trailing: .text("\(urls.count)"),
                    accessibilityLabel: "\(urls.count) files in tray"
                )
            )
        }
    }

    public func expandedView() -> AnyView? { AnyView(ShelfView(module: self)) }
}

struct ShelfView: View {
    let module: ShelfModule

    var body: some View {
        if module.items.isEmpty {
            VStack(spacing: 6) {
                Label("Drop files on the notch to hold them here", systemImage: "tray.and.arrow.down")
                    .foregroundStyle(.secondary)
                if module.canUndo {
                    Button("Undo clear") { module.undo() }.buttonStyle(.plain).font(.caption)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(module.items, id: \.self) { url in
                            ShelfItemView(url: url, module: module)
                        }
                    }
                }
                HStack(spacing: 12) {
                    Text(module.status ?? "Drag out to use · Right-click for more")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if module.canUndo { Button("Undo") { module.undo() } }
                    Button("Clear") { module.clear() }
                }
                .font(.caption)
                .buttonStyle(.plain)
            }
        }
    }
}

struct ShelfItemView: View {
    let url: URL
    let module: ShelfModule

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: FileActions.icon(for: url))
                .resizable()
                .frame(width: 40, height: 40)
            Text(url.lastPathComponent)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 64)
        }
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { FileActions.open(url) }
        .contextMenu {
            Button("Quick Look") { FileActions.quickLook(url) }
            Button("AirDrop") { FileActions.airDrop(url) }
            Button("Compress") { Task { await module.compress(url) } }
            Button("Show in Finder") { FileActions.revealInFinder(url) }
            Divider()
            Button("Remove from Tray") { module.remove(url) }
        }
        .help(url.path)
    }
}
