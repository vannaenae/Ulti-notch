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
    /// Files waiting for the user to pick a format.
    public private(set) var pendingConversion: [URL] = []
    /// The conversion that's going on, or the last one until its results have been read.
    public internal(set) var batch: ConversionBatch?
    /// Files that aren't where they were. Looked at while the tray is open.
    public internal(set) var missing: Set<URL> = []
    var available: [URL] { items.filter { !missing.contains($0) } }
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

    public func add(_ urls: [URL]) {
        let left = store?.add(urls) ?? 0
        status = left == 0 ? nil : "The tray is full at \(TrayLimit.files) files. \(left) didn't fit."
    }
    /// Only a name is kept, so a file can go while it's in the tray.
    func checkMissing() async {
        let gone = await ShelfStore.missing(of: items)
        if gone != missing { missing = gone }
    }
    public func remove(_ url: URL) { store?.remove(url); status = nil }
    public func clear() { store?.clear(); status = nil }
    public func undo() { store?.undo(); status = nil }

    public func compress(_ url: URL) async {
        status = "Compressing…"
        do {
            let zip = try await FileActions.compress(url)
            add([zip])
        } catch {
            status = "Couldn't compress \(url.lastPathComponent). \(FileConverter.explain(error, url))"
        }
    }

    /// Converts files and puts the results in the tray.
    public func convert(_ urls: [URL], to format: ConversionFormat) async {
        pendingConversion = []
        guard batch?.isDone != false else { return status = "One conversion at a time. Try again when this one is done." }
        guard !urls.isEmpty else { return }
        status = nil
        var run = ConversionBatch(urls, to: format) { didSet { show(run) } }
        var results: [URL] = []
        for (i, url) in urls.enumerated() {
            run.start(i)
            do {
                let result = try await FileConverter.convert(url, to: format) { fraction in
                    Task { @MainActor [weak self] in self?.progressed(fraction, in: i) }
                }
                results.append(result)
                run.finish(i, .done(result.lastPathComponent))
            } catch {
                run.finish(i, .failed(FileConverter.explain(error, url)))
            }
        }
        add(results)
        // Next to the original either way, so a full tray loses nothing.
        if run.failures.isEmpty {
            self.batch = nil
            status = status ?? run.summary
        }
        context?.withdraw(key: "convert")
        let isGood = run.failures.isEmpty
        context?.publish(key: "converted", content: ActivityContent(
            leading: .symbol("arrow.triangle.2.circlepath"), trailing: .symbol(isGood ? "checkmark" : "exclamationmark.triangle.fill", tint: isGood ? .positive : .warning),
            accessibilityLabel: run.summary, headline: run.summary), priority: .high, lifetime: .transient(seconds: 5), requestsPeek: true)
    }

    private func progressed(_ fraction: Double, in i: Int) {
        guard var batch, batch.current?.id == i else { return }
        batch.progress(fraction)
        show(batch)
    }

    /// In the tray and beside the notch: the file, the stage and how far it is.
    private func show(_ new: ConversionBatch) {
        batch = new
        guard let current = new.current else { return }
        context?.publish(key: "convert", content: ActivityContent(
            leading: .caption(current.name, new.stage), trailing: .progress(new.fraction), accessibilityLabel: "\(new.stage): \(current.name)"), priority: .normal)
    }

    /// Holds the files and asks which format, right in the tray.
    public func askToConvert(_ urls: [URL]) {
        add(urls)
        ask(urls)
    }

    func ask(_ urls: [URL]) {
        // Results of the last time would cover the choices.
        dismissResults()
        pendingConversion = ConversionFormat.choices(for: urls).isEmpty ? [] : urls
        if pendingConversion.isEmpty { status = ConversionFormat.problem(with: urls) }
    }

    func dismissResults() { if batch?.isDone == true { batch = nil } }

    public func compressAll(_ urls: [URL]) {
        Task {
            // Each file that works clears the message, so keep the one about a file that didn't.
            var failure: String?
            for url in urls {
                await compress(url)
                failure = status ?? failure
            }
            status = failure
        }
    }

    func cancelConversion() { pendingConversion = [] }

    public func perform(command id: String) async {
        if id == "clear" { clear() }
    }

    private func update(_ urls: [URL]) {
        items = urls
        missing.formIntersection(urls)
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
            if let batch = module.batch { BatchView(batch: batch) { module.dismissResults() } } else if module.items.isEmpty { empty } else { files }
        }
        .task(id: module.items) {
            while !Task.isCancelled {
                await module.checkMissing()
                try? await Task.sleep(for: .seconds(2))
            }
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
            if !module.pendingConversion.isEmpty { formats } else { footer }
        }
    }

    private var formats: some View {
        HStack(spacing: 6) {
            Text("Convert to").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            ForEach(ConversionFormat.choices(for: module.pendingConversion), id: \.format) { choice in
                // How many, when it isn't all of them.
                Button(choice.files.count == module.pendingConversion.count ? choice.format.label : "\(choice.format.label) (\(choice.files.count))") {
                    Task { await module.convert(choice.files, to: choice.format) }
                }
                .accessibilityIdentifier("convert.\(choice.format.label)")
                .buttonStyle(PillStyle(tint: .islandAccent))
            }
            Spacer()
            Button("Not now") { module.cancelConversion() }.buttonStyle(PillStyle())
        }
    }

    private var count: String {
        let files = module.items.count
        return (files >= TrayLimit.files ? "Full: \(files) files" : "\(files) \(files == 1 ? "file" : "files")") + (module.missing.isEmpty ? "" : ", \(module.missing.count) missing")
    }

    private var footer: some View {
            HStack(spacing: 8) {
                Text(module.status ?? count)
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
                Spacer()
                if module.canUndo { Button("Undo") { module.undo() }.buttonStyle(PillStyle()) }
                if !ConversionFormat.choices(for: module.available).isEmpty {
                    Button("Convert") { module.ask(module.available) }.buttonStyle(PillStyle())
                        .help("Turn these files into another format. The originals stay as they are.")
                }
                if module.available.count > 1 {
                    Button("Drag all") {}.buttonStyle(PillStyle())
                        .accessibilityIdentifier("tray.dragAll")
                        .help("Press and drag to take every file out")
                        .overlay { FilesDragArea(files: module.available) }
                }
                if !module.available.isEmpty { Button("AirDrop") { FileActions.airDrop(module.available) }.buttonStyle(PillStyle()) }
                Button("Clear") { module.clear() }.buttonStyle(PillStyle())
            }
    }
}

/// Each file of a conversion and how it went.
private struct BatchView: View {
    let batch: ConversionBatch
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) { ForEach(batch.entries) { row($0) } }
            }
            HStack(spacing: 8) {
                if batch.isDone {
                    Text(batch.summary).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    Spacer()
                    Button("OK", action: onClose).buttonStyle(PillStyle())
                } else {
                    Text(batch.stage).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
                    ProgressView(value: batch.fraction).tint(.islandAccent)
                }
            }
            .frame(height: 24)
        }
    }

    private func row(_ entry: ConversionBatch.Entry) -> some View {
        HStack(spacing: 7) {
            switch entry.outcome {
            case .waiting: Image(systemName: "circle").foregroundStyle(.white.opacity(0.35))
            case .converting: Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Color.islandAccent)
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            }
            Text(entry.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).frame(maxWidth: 150, alignment: .leading)
            switch entry.outcome {
            case .waiting: Text("Waiting").foregroundStyle(.white.opacity(0.5))
            case .converting: Text("Converting").foregroundStyle(.white.opacity(0.7))
            case .done(let name): Text(name).foregroundStyle(.white.opacity(0.7)).lineLimit(1).truncationMode(.middle)
            case .failed(let reason): Text(reason).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}

/// A plain sheet of paper until the real icon is there.
struct FileIcon: View {
    let id: String
    let load: @Sendable () async -> Image?
    @State private var icon: Image?

    var body: some View {
        (icon ?? Image(systemName: "doc.fill")).resizable().scaledToFit().foregroundStyle(.white.opacity(0.3))
            .task(id: id) { icon = await load() }
    }
}

struct ShelfItemView: View {
    let url: URL
    let module: ShelfModule
    @State private var isHovering = false

    private var isMissing: Bool { module.missing.contains(url) }

    var body: some View {
        if isMissing { tile.help("Not at \(url.path) any more").contextMenu { Button("Remove from Tray") { module.remove(url) } } } else { held }
    }

    private var tile: some View {
        VStack(spacing: 3) {
            if isMissing {
                Image(systemName: "questionmark.folder").font(.system(size: 20)).foregroundStyle(.orange).frame(width: 40, height: 32)
            } else {
                FileIcon(id: url.path) { await FileActions.thumbnail(for: url) }.frame(width: 40, height: 32)
            }
            Text(url.lastPathComponent).font(.system(size: 9.5)).strikethrough(isMissing).lineLimit(1).truncationMode(.middle)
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
        .accessibilityLabel(isMissing ? "\(url.lastPathComponent), missing" : url.lastPathComponent)
        .accessibilityIdentifier("tray.item.\(url.lastPathComponent)")
    }

    private var held: some View {
        tile
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { FileActions.open(url) }
        .contextMenu {
            Button("Open") { FileActions.open(url) }
            Button("Quick Look") { FileActions.quickLook(url) }
            Button("AirDrop") { FileActions.airDrop([url]) }
            let formats = ConversionFormat.options(forExtension: url.pathExtension)
            if !formats.isEmpty {
                Menu("Convert to") {
                    ForEach(formats) { format in Button(format.label) { Task { await module.convert([url], to: format) } } }
                }
            }
            Button("Compress") { Task { await module.compress(url) } }
            Button("Show in Finder") { FileActions.revealInFinder(url) }
            Divider()
            Button("Remove from Tray") { module.remove(url) }
        }
        .help(url.path)
    }
}
