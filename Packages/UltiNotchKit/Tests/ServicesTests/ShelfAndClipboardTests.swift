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
