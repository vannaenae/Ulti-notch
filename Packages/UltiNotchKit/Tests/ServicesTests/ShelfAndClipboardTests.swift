import Foundation
import Testing
@testable import Services

@Suite("File tray and clipboard")
@MainActor
struct ShelfAndClipboardTests {
    @Test func trayAddsRemovesAndUndoes() throws {
        let defaults = try #require(UserDefaults(suiteName: "ShelfTests-\(UUID().uuidString)"))
        let store = ShelfStore(defaults: defaults)
        let a = URL(fileURLWithPath: "/tmp/a.txt")
        let b = URL(fileURLWithPath: "/tmp/b.txt")
        store.add([a, b, a])
        #expect(store.items == [a, b])
        store.remove(a)
        #expect(store.items == [b])
        store.undo()
        #expect(store.items == [a, b])
        store.clear()
        #expect(store.items.isEmpty)
        store.undo()
        #expect(store.items == [a, b])
        #expect(!store.canUndo)
        #expect(defaults.stringArray(forKey: "shelf.items") == ["/tmp/a.txt", "/tmp/b.txt"])
    }

    @Test func undoKeepsWhatWasAddedSince() throws {
        let store = ShelfStore(defaults: try #require(UserDefaults(suiteName: "ShelfTests-\(UUID().uuidString)")))
        let a = URL(fileURLWithPath: "/tmp/a.txt"), b = URL(fileURLWithPath: "/tmp/b.txt")
        store.add([a])
        store.remove(a)
        store.add([b])
        store.undo()
        #expect(store.items == [a, b])

        let clipboard = ClipboardService()
        for text in ["one", "two"] { clipboard.insert(.init(kind: .text, text: text)) }
        clipboard.clear()
        clipboard.clear()
        for text in ["two", "three"] { clipboard.insert(.init(kind: .text, text: text)) }
        clipboard.undo()
        #expect(clipboard.items.map(\.text) == ["three", "two", "one"])
    }

    @Test func oldPicturesGoWhenTheyTakeTooMuchMemory() {
        let service = ClipboardService()
        func picture() -> ClipboardService.Item { .init(kind: .image, imageData: Data(count: 40_000_000), imageType: "public.png") }
        let pinned = picture(), old = ClipboardService.Item(kind: .text, text: "old")
        service.insert(pinned)
        service.togglePin(pinned)
        service.insert(old)
        let pictures = [picture(), picture(), picture()]
        for picture in pictures { service.insert(picture) }
        #expect(service.items.map(\.id) == [pictures[2].id, pictures[1].id, old.id, pinned.id])
    }

    @Test func trayIgnoresWebLinks() throws {
        let store = ShelfStore(defaults: try #require(UserDefaults(suiteName: "ShelfTests-\(UUID().uuidString)")))
        store.add([try #require(URL(string: "https://example.com"))])
        #expect(store.items.isEmpty)
    }

    @Test func zipNamesNeverOverwrite() {
        let taken: Set<String> = ["/x/Doc.pdf.zip", "/x/Doc.pdf 2.zip"]
        let url = FileActions.uniqueURL(URL(fileURLWithPath: "/x/Doc.pdf.zip")) { taken.contains($0) }
        #expect(url.path == "/x/Doc.pdf 3.zip")
    }

    /// A file sits at the top of its zip; a folder keeps its name.
    @Test func zipHoldsOnlyWhatWasDropped() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZipTests-\(UUID().uuidString)/Trip")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("a.txt")
        try Data("hello".utf8).write(to: file)
        let fileZip = try await FileActions.compress(file), folderZip = try await FileActions.compress(folder)
        #expect(try names(in: fileZip).contains("a.txt"))
        #expect(try names(in: folderZip).contains("Trip/a.txt"))
    }

    private func names(in zip: URL) throws -> [String] {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        process.arguments = ["-1", zip.path]
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    @Test func classifiesClipboardText() {
        #expect(ClipboardService.classify("#FF8800") == .color)
        #expect(ClipboardService.classify("https://apple.com/mac") == .link)
        #expect(ClipboardService.classify("see https://apple.com") == .text)
        #expect(ClipboardService.classify("hello") == .text)
    }

    @Test func historyDedupesKeepsPinsAndCaps() {
        let service = ClipboardService()
        service.insert(.init(kind: .text, text: "first"))
        service.togglePin(service.items[0])
        for i in 0..<60 { service.insert(.init(kind: .text, text: "item \(i)")) }
        #expect(service.items.count == 51) // 50 newest + 1 pinned
        #expect(service.items.contains { $0.text == "first" && $0.isPinned })

        service.insert(.init(kind: .text, text: "item 30"))
        #expect(service.items.first?.text == "item 30")
        #expect(service.items.filter { $0.text == "item 30" }.count == 1)

        service.clear()
        #expect(service.items.map(\.text) == ["first"])
        service.undo()
        #expect(service.items.count == 51)
    }
}
