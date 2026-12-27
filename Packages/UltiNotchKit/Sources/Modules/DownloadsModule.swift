import NotchModuleKit
import Observation
import Services
import SwiftUI

/// A ring beside the notch while something downloads, its name when it's done, and a list of
/// what has finished.
@MainActor
@Observable
public final class DownloadsModule: NotchModule {
    // ponytail: off until checked on a real Mac that following Downloads never brings up a permission prompt.
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.downloads",
        name: "Downloads",
        summary: "Shows how far a download is, tells you when it's done, and lists the ones that finished.",
        symbolName: "arrow.down.circle.fill",
        surfaces: [.compact, .expanded],
        commands: [CommandDescriptor(id: "clear", title: "Clear finished downloads", keywords: ["list", "empty"], symbolName: "trash")],
        services: [DownloadService.key.name]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { DownloadsModule() }
    }

    struct Finished: Codable, Identifiable, Equatable {
        var id = UUID()
        var name: String
        var file: URL?
        var date: Date
    }

    static let announceKey = "downloads.announce"
    static let limit = NumberSetting("downloads.limit", 20)
    private static let listKey = "downloads.finished"

    /// Newest first. Kept between launches, only on this Mac.
    private(set) var finished: [Finished] = []
    private(set) var running: (count: Int, percent: Int)?
    var notice: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: DownloadService?
    @ObservationIgnored private var subscription: Int?

    public convenience init() { self.init(defaults: .standard) }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        finished = defaults.data(forKey: Self.listKey).flatMap { try? JSONDecoder().decode([Finished].self, from: $0) } ?? []
    }

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(DownloadService.key) else { return }
        self.service = service
        subscription = service.events.subscribe { [weak self] in self?.show($0) }
    }

    public func deactivate() async {
        if let subscription { service?.events.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
        running = nil
    }

    public func expandedView() -> AnyView? { AnyView(DownloadsView(module: self)) }

    public func perform(command id: String) async { if id == "clear" { clear() } }

    func clear() { save([]) }

    func open(_ item: Finished) {
        guard let file = item.file, FileActions.open(file) else {
            let text = "“\(item.name)” has moved or been deleted"
            notice = text
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                if self?.notice == text { self?.notice = nil }
            }
            return
        }
        notice = nil
    }

    private func save(_ list: [Finished]) {
        finished = Array(list.prefix(Self.limit.value))
        notice = nil
        defaults.set(try? JSONEncoder().encode(finished), forKey: Self.listKey)
    }

    func show(_ event: DownloadService.Event) {
        switch event {
        case .running(_, nil):
            running = nil
            context?.withdraw(key: "running")
        case .running(let count, let fraction?):
            // Whole percents, so the island isn't redrawn for changes nobody can see.
            let percent = Int(fraction * 100)
            if running?.count != count || running?.percent != percent { running = (count, percent) }
            context?.publish(key: "running", content: ActivityContent(
                leading: .symbol("arrow.down.circle.fill"), trailing: .progress(Double(percent) / 100),
                accessibilityLabel: "\(count == 1 ? "Downloading" : "\(count) downloads"), \(percent) percent"))
        case .finished(let name, let file):
            // Downloaded again: once in the list is enough.
            save([Finished(name: name, file: file, date: Date())] + finished.filter { $0.file != file || file == nil })
            guard NumberSetting(Self.announceKey, 1).value != 0 else { return }
            context?.publish(key: "finished", content: ActivityContent(
                leading: .symbol("arrow.down.circle.fill"), trailing: .symbol("checkmark", tint: .positive),
                accessibilityLabel: "\(name) downloaded", headline: name),
                priority: .high, lifetime: .transient(seconds: 4), requestsPeek: true)
        }
    }
}

struct DownloadsView: View {
    let module: DownloadsModule

    var body: some View {
        if module.finished.isEmpty, module.running == nil {
            VStack(spacing: 6) {
                Image(systemName: "arrow.down.circle").font(.system(size: 24, weight: .light))
                Text("Finished downloads show up here").font(.system(size: 12))
            }
            .foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    if let running = module.running, module.notice == nil {
                        Text(running.count == 1 ? "Downloading" : "Downloading \(running.count) files")
                        ProgressView(value: Double(running.percent), total: 100).controlSize(.small).tint(.islandAccent)
                        Text("\(running.percent)%").monospacedDigit()
                    } else {
                        Text(module.notice ?? "Completed").lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Button("Clear") { module.clear() }.buttonStyle(PillStyle()).help("Empties this list. The files stay where they are.")
                    }
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                .frame(height: 22)
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 2) { ForEach(module.finished.prefix(DownloadsModule.limit.value)) { row($0) } }
                }
            }
        }
    }

    private func row(_ item: DownloadsModule.Finished) -> some View {
        HStack(spacing: 4) {
            Button { module.open(item) } label: {
                HStack(spacing: 8) {
                    FileIcon(id: item.name) { [name = item.name] in await FileActions.icon(named: name) }.frame(width: 18, height: 18)
                    Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(Calendar.current.isDateInToday(item.date) ? item.date.formatted(date: .omitted, time: .shortened) : item.date.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .help("Open")
            if let file = item.file {
                IslandButton("magnifyingglass", label: "Show in Finder", size: 10) { FileActions.revealInFinder(file) }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))
    }
}
