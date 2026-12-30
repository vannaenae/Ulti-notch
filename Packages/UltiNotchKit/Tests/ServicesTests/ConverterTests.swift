import AVFoundation
import AppKit
import NotchCore
import PDFKit
import Testing
@testable import Services

/// Real conversions of real files, no mocks.
@Suite("File conversion")
struct ConverterTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func imagesConvertAndKeepTheirSize() async throws {
        let source = try folder().appendingPathComponent("photo.png")
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 48, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(rep.representation(using: .png, properties: [:])).write(to: source)
        for format in [ConversionFormat.jpg, .heic] {
            let result = try await FileConverter.convert(source, to: format)
            #expect(result.pathExtension == format.rawValue)
            let image = try #require(NSImageRep(contentsOf: result))
            #expect(image.pixelsWide == 64 && image.pixelsHigh == 48)
        }
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func soundsConvert() async throws {
        let result = try folder().appendingPathComponent("ping.aiff")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/System/Library/Sounds/Ping.aiff"), to: result)
        let converted = try await FileConverter.convert(result, to: .m4a)
        #expect(try await AVURLAsset(url: converted).load(.duration).seconds > 0.1)
    }

    /// A page with a red square in its top-left corner, whose crop box doesn't start at zero.
    private func makePDF(pages: Int, rotation: Int = 0) throws -> URL {
        let url = try folder().appendingPathComponent("Report.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 500)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        let crop = withUnsafeBytes(of: CGRect(x: 50, y: 50, width: 300, height: 400)) { Data($0) }
        for _ in 0..<pages {
            context.beginPDFPage([kCGPDFContextCropBox as String: crop] as CFDictionary)
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 50, y: 350, width: 100, height: 100))
            context.endPDFPage()
        }
        context.closePDF()
        // Not PDFDocument.write(to:): with two tests saving a Report.pdf at once, one save failed and one test got the other's pages.
        if rotation != 0 {
            let pdf = try #require(PDFDocument(url: url))
            for i in 0..<pages { pdf.page(at: i)?.rotation = rotation }
            try #require(pdf.dataRepresentation()).write(to: url, options: .atomic)
        }
        return url
    }

    private func isRed(_ image: NSBitmapImageRep, _ x: Double, _ y: Double) -> Bool {
        let c = image.colorAt(x: Int(Double(image.pixelsWide) * x), y: Int(Double(image.pixelsHigh) * y))
        return (c?.redComponent ?? 0) > 0.8 && (c?.greenComponent ?? 1) < 0.3
    }

    @Test func pdfPagesBecomePictures() async throws {
        for format in [ConversionFormat.png, .jpg] {
            let result = try await FileConverter.convert(makePDF(pages: 1), to: format)
            #expect(result.lastPathComponent == "Report.\(format.rawValue)")
            let image = try #require(NSBitmapImageRep(data: Data(contentsOf: result)))
            #expect(abs(image.pixelsWide - 833) <= 1 && abs(image.pixelsHigh - 1111) <= 1)
            #expect(isRed(image, 0.1, 0.1) && !isRed(image, 0.9, 0.1) && !isRed(image, 0.1, 0.9))
        }
        let turned = try await FileConverter.convert(makePDF(pages: 1, rotation: 90), to: .png)
        let image = try #require(NSBitmapImageRep(data: Data(contentsOf: turned)))
        #expect(image.pixelsWide > image.pixelsHigh)
        #expect(isRed(image, 0.9, 0.1) && !isRed(image, 0.1, 0.1))
    }

    @Test func severalPagesGoInAFolder() async throws {
        let result = try await FileConverter.convert(makePDF(pages: 3), to: .jpg)
        #expect(result.lastPathComponent == "Report")
        #expect(try FileManager.default.contentsOfDirectory(atPath: result.path).sorted() == ["Report 1.jpg", "Report 2.jpg", "Report 3.jpg"])
    }

    @Test func documentsBecomePDFs() async throws {
        let words = (1...400).map { "Line \($0) of the résumé" }.joined(separator: "\n")
        let text = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 12)])
        for (ext, type) in [("docx", NSAttributedString.DocumentType.officeOpenXML), ("rtf", .rtf), ("odt", .openDocument), ("txt", nil), ("md", nil)] as [(String, NSAttributedString.DocumentType?)] {
            let source = try folder().appendingPathComponent("Letter.\(ext)")
            let data = try type.map { try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: $0]) } ?? Data(words.utf8)
            try data.write(to: source)
            let result = try await FileConverter.convert(source, to: .pdf)
            let pdf = try #require(PDFDocument(url: result), "\(ext)")
            let found = pdf.string ?? ""
            #expect(pdf.pageCount > 3 && found.contains("Line 1 of the résumé") && found.contains("Line 400 of the résumé"), "\(ext)")
            if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                let picture = try #require(pdf.page(at: 0)?.thumbnail(of: CGSize(width: 600, height: 850), for: .mediaBox).tiffRepresentation)
                try NSBitmapImageRep(data: picture)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("T-\(ext).png"))
            }
        }
    }

    @Test func picturesBecomePDFs() async throws {
        let source = try folder().appendingPathComponent("photo.png")
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2000, pixelsHigh: 1000, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(rep.representation(using: .png, properties: [:])).write(to: source)
        let pdf = try #require(PDFDocument(url: try await FileConverter.convert(source, to: .pdf)))
        #expect(pdf.pageCount == 1 && pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 842, height: 421))
    }

    @Test func nothingIsLostQuietly() async throws {
        let place = try folder()
        for (name, contents) in [("pictures.docx", "PK word/media/image1.png"), ("broken.pdf", "nope"), ("empty.txt", "")] {
            let source = place.appendingPathComponent(name)
            try Data(contents.utf8).write(to: source)
            await #expect(throws: FileConverter.Failed.self) { try await FileConverter.convert(source, to: name.hasSuffix("pdf") ? .png : .pdf) }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).count == 3, "no half-made files")
    }

    @Test func brokenFilesFailCleanly() async throws {
        let bad = try folder().appendingPathComponent("bad.png")
        try Data("nope".utf8).write(to: bad)
        await #expect(throws: (any Error).self) { try await FileConverter.convert(bad, to: .jpg) }
    }

    @Test func playersAnswerInOneLineEach() {
        #expect(PlayerScript.parse("true\nspotify:track:abc") == .init(isShuffling: true, spotifyTrack: "spotify:track:abc"))
        #expect(PlayerScript.parse("false\rspotify:local:x") == .init(isShuffling: false, spotifyTrack: nil))
        #expect(PlayerScript.parse("false\n") == .init(isShuffling: false, spotifyTrack: nil))
        #expect(PlayerScript.parse("true\nspotify:track:abc\n73") == .init(isShuffling: true, spotifyTrack: "spotify:track:abc", volume: 73))
        #expect(PlayerScript.parse("false\n\n0") == .init(isShuffling: false, spotifyTrack: nil, volume: 0))
    }

    @Test func likesGoToTheLibrary() {
        let request = SpotifyService.request("PUT", "me/library", "spotify:track:abc")
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.absoluteString == "https://api.spotify.com/v1/me/library?uris=spotify:track:abc")
        #expect(SpotifyService.isClientID(String(repeating: "a1", count: 16)))
        #expect(!SpotifyService.isClientID("https://example.com"))
    }

    @Test func lyricsRequestSendsOnlyTheSong() throws {
        let request = try #require(LyricsFetcher.request(for: MediaTrack(title: "A+B", artist: "Me & You", isPlaying: true, duration: 61.7)))
        #expect(request.url?.absoluteString == "https://lrclib.net/api/get?track_name=A%2BB&artist_name=Me%20%26%20You&duration=61")
        let search = LyricsFetcher.searchRequest(for: MediaTrack(title: "A - Remastered 2011", artist: "Me", album: "X", isPlaying: true, duration: 61))
        #expect(search?.url?.absoluteString == "https://lrclib.net/api/search?track_name=A&artist_name=Me")
        #expect(LyricsFetcher.request(for: MediaTrack(title: "Untitled video", isPlaying: true)) == nil)
    }
}
