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
        HStack(spacing: 12) {
            if module.items.isEmpty { empty } else { files }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 24, weight: .light))
            Text("Drop files here").font(.system(size: 12, weight: .medium))
            if module.canUndo { Button("Undo") { module.undo() }.buttonStyle(PillStyle()) }
        }
        .foregroundStyle(.white.opacity(0.6))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        )
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(module.items, id: \.self) { ShelfItemView(url: $0, module: module) }
                }
            }
            HStack(spacing: 8) {
                Text(module.status ?? "\(module.items.count) \(module.items.count == 1 ? "file" : "files")")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                Spacer()
                if module.canUndo { Button("Undo") { module.undo() }.buttonStyle(PillStyle()) }
                Button("AirDrop all") { FileActions.airDrop(module.items) }.buttonStyle(PillStyle())
                Button("Clear") { module.clear() }.buttonStyle(PillStyle())
            }
        }
    }
}

struct ShelfItemView: View {
    let url: URL
    let module: ShelfModule
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: FileActions.icon(for: url)).resizable().frame(width: 32, height: 32)
            Text(url.lastPathComponent).font(.system(size: 9.5)).lineLimit(1).truncationMode(.middle)
        }
        .padding(6)
        .frame(width: 74, height: 62)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(isHovering ? 0.13 : 0.06)))
        .overlay(alignment: .topTrailing) {
            if isHovering {
                IslandButton("xmark.circle.fill", label: "Remove", size: 11) { module.remove(url) }
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { FileActions.open(url) }
        .contextMenu {
            Button("Open") { FileActions.open(url) }
            Button("Quick Look") { FileActions.quickLook(url) }
            Button("AirDrop") { FileActions.airDrop([url]) }
            Button("Compress") { Task { await module.compress(url) } }
            Button("Show in Finder") { FileActions.revealInFinder(url) }
            Divider()
            Button("Remove from Tray") { module.remove(url) }
        }
        .help(url.path)
        .accessibilityLabel(url.lastPathComponent)
    }
}
