import Foundation
import NotchCore

/// Files held in the tray. Stores references (paths), never copies, so the tray costs
/// no disk space. Survives relaunch. Removing or clearing can be undone once.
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
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        changes.send(items)
    }

    public func stop() {}

    public func add(_ urls: [URL]) {
        var seen = Set(items)
        let new = urls.filter { $0.isFileURL && seen.insert($0).inserted }
        guard !new.isEmpty else { return }
        save(items + new)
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
        save(previous + items.filter { !previous.contains($0) })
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
