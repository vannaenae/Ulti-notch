import Foundation
import NotchCore

/// Files held in the tray. Stores references (paths), never copies, so the tray costs
/// no disk space and dragging out or clearing never touches the files. Survives relaunch. Removing or clearing can be undone once.
@MainActor
public final class ShelfStore: ServiceLifecycle {
    public static let key = ServiceKey<ShelfStore>("shelf")

    public private(set) var items: [URL] = []
    public let changes = Broadcast<[URL]>()
    private var beforeLastRemoval: [URL]?
    private let defaults: UserDefaults
    private let defaultsKey = "shelf.items"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func start() {
        items = (Edition.isAppStore ? bookmarked() : (defaults.stringArray(forKey: defaultsKey) ?? []).map { URL(fileURLWithPath: $0) })
        changes.send(items)
    }

    public func stop() {}

    /// How many didn't fit.
    @discardableResult
    public func add(_ urls: [URL]) -> Int {
        let held = Set(items), new = TrayLimit.fitting(urls, into: items)
        if !new.isEmpty { save(items + new) }
        return Set(urls.filter { $0.isFileURL && !held.contains($0) }).count - new.count
    }

    /// Those that were deleted, renamed or moved, or are on a disk that isn't connected. Asked away
    /// from the main thread: a sleeping network disk can take its time.
    public nonisolated static func missing(of urls: [URL]) async -> Set<URL> {
        Set(urls.filter { !FileManager.default.fileExists(atPath: $0.path) })
    }

    public func remove(_ url: URL) {
        beforeLastRemoval = items
        save(items.filter { $0 != url })
    }

    public func clear() {
        guard !items.isEmpty else { return }
        beforeLastRemoval = items
        save([])
    }

    public var canUndo: Bool { beforeLastRemoval != nil }

    public func undo() {
        guard let previous = beforeLastRemoval else { return }
        beforeLastRemoval = nil
        // What was dropped since stays.
        save(previous + TrayLimit.fitting(items, into: previous))
    }

    private func save(_ new: [URL]) {
        items = new
        defaults.set(new.map(\.path), forKey: defaultsKey)
        if Edition.isAppStore { defaults.set(new.compactMap(Self.bookmark), forKey: Self.bookmarksKey) }
        changes.send(new)
    }

    // MARK: Sandbox

    // A dropped file is only open to a sandboxed app until it quits. A bookmark keeps it open.
    private static let bookmarksKey = "shelf.bookmarks"

    private static func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }

    // ponytail: access is never handed back; macOS allows far more files than a tray holds.
    private func bookmarked() -> [URL] {
        (defaults.array(forKey: Self.bookmarksKey) as? [Data] ?? []).compactMap { data in
            var isStale = false
            let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
            _ = url?.startAccessingSecurityScopedResource()
            return url
        }
    }
}
