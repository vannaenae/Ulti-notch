import AppKit
import NotchCore
import Quartz
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Finder-style actions on a file. The only place modules reach AppKit file APIs.
@MainActor
public enum FileActions {
    /// Found and drawn away from the main thread: the first look at a new kind of file can take
    /// seconds, and used to freeze the notch right after a drop.
    public nonisolated static func icon(for url: URL) async -> Image? { draw(NSWorkspace.shared.icon(forFile: url.path)) }

    /// What's in it, for pictures and documents, or else its icon. Quick Look reads it on this Mac
    /// and keeps the small pictures itself, so a tray of huge photos stays light.
    public nonisolated static func thumbnail(for url: URL) async -> Image? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 40, height: 32), scale: 2, representationTypes: .thumbnail)
        if let small = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { return Image(decorative: small.cgImage, scale: 2) }
        return await icon(for: url)
    }

    /// For a name alone: looking at the file itself could bring up a permission prompt.
    public nonisolated static func icon(named name: String) async -> Image? {
        draw(NSWorkspace.shared.icon(for: UTType(filenameExtension: (name as NSString).pathExtension) ?? .data))
    }

    private nonisolated static func draw(_ icon: NSImage) -> Image? {
        var size = CGRect(x: 0, y: 0, width: 64, height: 64)
        return icon.cgImage(forProposedRect: &size, context: nil, hints: nil).map { Image(decorative: $0, scale: 1) }
    }

    /// False when it's gone.
    @discardableResult
    public static func open(_ url: URL) -> Bool { NSWorkspace.shared.open(url) }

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

    /// In the sandbox the home folder is the app's own, with a link to the real Downloads.
    public nonisolated static var downloads: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").resolvingSymlinksInPath()
    }

    /// Where a file made from `url` goes: beside it, or in Downloads from the App Store
    /// edition, which may read a dropped file but not write next to it.
    nonisolated static func resultFolder(for url: URL) -> URL {
        Edition.isAppStore ? downloads : url.deletingLastPathComponent()
    }

    /// Zips to "Name.zip", "Name 2.zip", ..., like Finder's Compress.
    public static func compress(_ url: URL) async throws -> URL {
        let destination = uniqueURL(resultFolder(for: url).appendingPathComponent(url.lastPathComponent + ".zip"))
        try await Task.detached {
            var source = url
            // A dropped file is open to this app but not to the tools it starts, so ditto gets a copy.
            let copies = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: copies) }
            if Edition.isAppStore {
                try FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
                let copy = copies.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                source = copy
            }
            // For a file, --keepParent would put it inside a folder named after the one it came from.
            let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc"] + (isFolder ? ["--keepParent"] : []) + [source.path, destination.path]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                // Half a zip looks like a good one.
                try? FileManager.default.removeItem(at: destination)
                throw CocoaError(.fileWriteUnknown)
            }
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
