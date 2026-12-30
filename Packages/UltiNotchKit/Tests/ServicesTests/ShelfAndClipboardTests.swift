import AppKit
import NotchCore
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
    }

    @Test func clearingTheClipboardDeletes() {
        let clipboard = ClipboardService()
        for text in ["one", "two"] { clipboard.insert(.init(kind: .text, text: text)) }
        clipboard.insert(.init(kind: .image, imageData: Data(count: 100), imageType: "public.png"))
        clipboard.togglePin(clipboard.items[1])
        clipboard.clear()
        #expect(clipboard.items.map(\.text) == ["two"])
        clipboard.clear(keepsPinned: false)
        #expect(clipboard.items.isEmpty)
        // Nothing else in the service holds on to a copy.
        for child in Mirror(reflecting: clipboard).children { #expect(!String(reflecting: child.value).contains("two"), "\(child.label ?? "")") }
    }

    /// Off until the user agrees, and off again deletes what was there. Never touches the real clipboard's contents.
    @Test func clipboardWaitsForAYes() async throws {
        let key = ClipboardService.agreed.key
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let clipboard = ClipboardService()
        clipboard.start()
        #expect(!clipboard.isLooking)
        UserDefaults.standard.set(true, forKey: key)
        for _ in 0..<100 where !clipboard.isLooking { try await Task.sleep(for: .milliseconds(10)) }
        #expect(clipboard.isLooking && clipboard.items.isEmpty)
        clipboard.insert(.init(kind: .text, text: "kept"))
        UserDefaults.standard.set(false, forKey: key)
        for _ in 0..<100 where clipboard.isLooking { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!clipboard.isLooking && clipboard.items.isEmpty)
        clipboard.stop()
    }

    @Test func markedCopiesAreNotRead() throws {
        let pasteboard = NSPasteboard(name: .init("UltiNotchTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        func read(_ text: String, marks: [String] = []) -> String? {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            for mark in marks { pasteboard.setString("", forType: .init(mark)) }
            return ClipboardService.read(pasteboard)?.text
        }
        #expect(read("hello there") == "hello there")
        for mark in ClipboardRules.secretTypes { #expect(read("hello there", marks: [mark]) == nil, "\(mark)") }
        #expect(read("Xk9#mQ2p!") == nil && read(String(repeating: "a ", count: 600_000)) == nil)
    }

    @Test func oldCopiesGoAndPinsStay() {
        let clipboard = ClipboardService()
        let long = Date().addingTimeInterval(-25 * 3600)
        clipboard.insert(.init(kind: .text, text: "pinned", date: long.addingTimeInterval(7200)))
        clipboard.togglePin(clipboard.items[0])
        clipboard.insert(.init(kind: .text, text: "old", date: long))
        clipboard.insert(.init(kind: .text, text: "new"))
        #expect(clipboard.items.map(\.text) == ["new", "pinned"])
    }

    @Test func pinsHaveALimitToo() {
        let clipboard = ClipboardService()
        for _ in 0..<2 {
            clipboard.insert(.init(kind: .image, imageData: Data(count: 60_000_000), imageType: "public.png"))
        }
        #expect(clipboard.togglePin(clipboard.items[0]))
        clipboard.insert(.init(kind: .image, imageData: Data(count: 60_000_000), imageType: "public.png"))
        #expect(!clipboard.togglePin(clipboard.items[0]) && clipboard.items.count == 2)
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

    @Test func trayHoldsSoManyAndKeepsWhatWentMissing() async throws {
        let defaults = try #require(UserDefaults(suiteName: "ShelfTests-\(UUID().uuidString)"))
        let store = ShelfStore(defaults: defaults)
        let files = (0..<60).map { URL(fileURLWithPath: "/nowhere/\($0).txt") }
        #expect(store.add(files) == 10 && store.items.count == 50)
        #expect(store.add([files[0]]) == 0 && store.add([files[59], files[59]]) == 1)
        // Gone files stay in the tray, marked as missing, also after a relaunch.
        let again = ShelfStore(defaults: defaults)
        again.start()
        #expect(again.items.count == 50)
        #expect(await ShelfStore.missing(of: [files[0], URL(fileURLWithPath: "/")]) == [files[0]])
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
    }
}
