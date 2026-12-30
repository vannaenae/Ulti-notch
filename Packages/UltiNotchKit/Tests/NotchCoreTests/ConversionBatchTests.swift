import Foundation
import Testing
@testable import NotchCore

@Suite("Converting several files")
struct ConversionBatchTests {
    private func files(_ names: String...) -> [URL] { names.map { URL(fileURLWithPath: "/x/\($0)") } }

    @Test func oneFailureDoesNotStopTheRest() {
        var batch = ConversionBatch(files("a.heic", "b.heic", "c.heic"), to: .jpg)
        #expect(batch.fraction == 0 && batch.stage == "Converting 1 of 3" && batch.current == nil)
        batch.start(0)
        batch.finish(0, .done("a.jpg"))
        batch.start(1)
        #expect(batch.current?.name == "b.heic" && batch.stage == "Converting 2 of 3")
        batch.finish(1, .failed("why"))
        batch.start(2)
        batch.progress(0.5)
        // Never backwards.
        batch.progress(0.2)
        #expect(abs(batch.fraction - 2.5 / 3) < 0.001 && !batch.isDone)
        batch.finish(2, .done("c.jpg"))
        #expect(batch.isDone && batch.fraction == 1 && batch.failures.map(\.name) == ["b.heic"] && batch.summary == "2 converted, 1 failed")
    }

    @Test func oneFileSaysItsName() {
        var batch = ConversionBatch(files("a.mov"), to: .mp4)
        batch.start(0)
        #expect(batch.stage == "Converting to MP4")
        batch.finish(0, .done("a.mp4"))
        #expect(batch.summary == "a.mp4 is ready")
        batch.finish(0, .failed("why"))
        #expect(batch.summary == "Couldn't convert a.mov")
    }

    @Test func mixedFilesEachHaveTheirFormats() {
        let choices = ConversionFormat.choices(for: files("a.heic", "b.pdf", "c.mov", "d.zip", "e.png"))
        #expect(choices.first?.format == .jpg && choices.first?.files.map(\.lastPathComponent) == ["a.heic", "b.pdf", "e.png"])
        #expect(choices.first { $0.format == .mp4 }?.files.count == 1)
        #expect(!choices.contains { $0.files.contains { $0.pathExtension == "zip" } })
        #expect(ConversionFormat.choices(for: files("d.zip")).isEmpty)
    }

    @Test func problemsInPlainWords() {
        func words(_ there: Bool = true, _ read: Bool = true, _ save: Bool = true, _ space: Int? = nil, _ protected: Bool = false) -> String {
            ConversionProblem.words(isThere: there, isReadable: read, canSave: save, freeSpace: space, isProtected: protected)
        }
        #expect(words(false, false).hasPrefix("It was moved") && words(true, false).contains("read it") && words(true, true, false).contains("save"))
        #expect(words(true, true, true, 0).contains("disk is full") && words(true, true, true, nil, true).contains("copy-protected") && words().contains("damaged"))
    }

    @Test func trayStopsAtItsLimit() {
        let held = (0..<48).map { URL(fileURLWithPath: "/\($0)") }
        let new = files("a", "a", "b", "c", "d") + [URL(string: "https://example.com")!, held[0]]
        #expect(TrayLimit.fitting(new, into: held) == files("a", "b"))
    }
}
