import Foundation
import NotchCore

/// Follows downloads that browsers and AirDrop announce to macOS for the Downloads folder
/// (the same announcement that draws the bar on the file's icon in Finder). It never reads
/// the folder itself.
@MainActor
public final class DownloadService: ServiceLifecycle {
    public static let key = ServiceKey<DownloadService>("downloads")

    public enum Event: Equatable, Sendable {
        /// How far all running downloads are together, 0...1. Nil when none are left.
        case running(count: Int, fraction: Double?)
        /// `file` is nil when macOS never said where it went.
        case finished(name: String, file: URL?)
    }

    public let events = Broadcast<Event>()
    private var active: [ObjectIdentifier: Progress] = [:]
    /// Kept from while it runs: macOS drops the file from the announcement once it ends.
    private var files: [ObjectIdentifier: URL] = [:]
    private var subscriber: Any?
    private var sampling: Task<Void, Never>?
    private let folder: URL

    public init(folder: URL = FileActions.downloads) {
        self.folder = folder
    }

    public func start() {
        // Foundation runs both blocks on the main thread.
        subscriber = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
            MainActor.assumeIsolated { self?.began(progress) }
            return { MainActor.assumeIsolated { self?.ended(progress) } }
        }
    }

    public func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        sampling?.cancel()
        sampling = nil
        active = [:]
        files = [:]
    }

    private func began(_ progress: Progress) {
        if let kind = progress.fileOperationKind, kind != .downloading, kind != .receiving { return }
        active[ObjectIdentifier(progress)] = progress
        guard sampling == nil else { return }
        // Twice a second, and only while something is downloading.
        sampling = Task { [weak self] in
            while !Task.isCancelled {
                self?.report()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func ended(_ progress: Progress) {
        let file = files.removeValue(forKey: ObjectIdentifier(progress))
        guard active.removeValue(forKey: ObjectIdentifier(progress)) != nil else { return }
        if active.isEmpty {
            sampling?.cancel()
            sampling = nil
        }
        report()
        if progress.isFinished || progress.fractionCompleted >= 0.999 {
            let name = Self.displayName(file)
            events.send(.finished(name: name, file: file?.deletingLastPathComponent().appendingPathComponent(name)))
        }
    }

    private func report() {
        for (id, progress) in active {
            if let url = progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL { files[id] = url }
        }
        let known = active.values.filter { !$0.isIndeterminate }.map(\.fractionCompleted)
        let average = active.isEmpty ? nil : known.isEmpty ? 0 : known.reduce(0, +) / Double(known.count)
        events.send(.running(count: active.count, fraction: average.map { min(1, max(0, $0)) }))
    }

    /// "film.mp4.crdownload" is "film.mp4" to a person.
    nonisolated static func displayName(_ url: URL?) -> String {
        guard let url else { return "Download" }
        return ["crdownload", "download", "part"].contains(url.pathExtension) ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
    }
}
