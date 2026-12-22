import AppKit
import Quartz

/// Finder-style actions on a file. The only place modules reach AppKit file APIs.
@MainActor
public enum FileActions {
    public static func icon(for url: URL) -> NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    public static func open(_ url: URL) { NSWorkspace.shared.open(url) }

    public static func revealInFinder(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    public static func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }

    private static var quickLookSource: QuickLookSource?

    public static func quickLook(_ url: URL) {
        guard let panel = QLPreviewPanel.shared() else { return }
        let source = QuickLookSource(url: url)
        quickLookSource = source
        panel.dataSource = source
        panel.reloadData()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// Zips next to the original ("Name.zip", "Name 2.zip", ...), like Finder's Compress.
    public static func compress(_ url: URL) async throws -> URL {
        let destination = uniqueURL(url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".zip"))
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, destination.path]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        }.value
        return destination
    }

    nonisolated static func uniqueURL(_ url: URL, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> URL {
        guard exists(url.path) else { return url }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let candidate = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            if !exists(candidate.path) { return candidate }
            n += 1
        }
    }
}

private final class QuickLookSource: NSObject, QLPreviewPanelDataSource {
    let url: URL
    init(url: URL) { self.url = url }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        url as NSURL
    }
}
