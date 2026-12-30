import AppKit
import AVFoundation
import ImageIO
import NotchCore
import PDFKit
import UniformTypeIdentifiers

/// Converts files with what macOS ships. The original is never changed.
public enum FileConverter {
    public struct Failed: Error {
        /// Shown in the tray, when there's something useful to say.
        public var reason: String?
    }

    /// Why it failed and what to do, for people.
    public static func explain(_ error: any Error, _ url: URL) -> String {
        if let reason = (error as? Failed)?.reason { return reason }
        let files = FileManager.default, folder = FileActions.resultFolder(for: url)
        return ConversionProblem.words(
            isThere: files.fileExists(atPath: url.path), isReadable: files.isReadableFile(atPath: url.path), canSave: files.isWritableFile(atPath: folder.path),
            freeSpace: (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity,
            isProtected: (error as? AVError)?.code == .contentIsProtected)
    }

    /// `progress` gets 0...1, for films and sound only: macOS doesn't tell for the rest, which take a moment.
    public static func convert(_ url: URL, to format: ConversionFormat, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        let name = url.deletingPathExtension().lastPathComponent
        let folder = FileActions.resultFolder(for: url)
        let isPDF = url.pathExtension.lowercased() == "pdf"
        let pages = isPDF ? PDFDocument(url: url) : nil
        if isPDF {
            guard let pages, pages.pageCount > 0 else { throw Failed(reason: "This PDF is empty or damaged. Open it in Preview to check.") }
            guard !pages.isLocked else { throw Failed(reason: "This PDF needs a password. Save a copy without one in Preview first.") }
        }
        // One picture per page: several go in a folder of their own.
        let isFolder = (pages?.pageCount ?? 1) > 1
        let target = FileActions.uniqueURL(isFolder ? folder.appendingPathComponent(name)
            : folder.appendingPathComponent(name).appendingPathExtension(format.rawValue))
        do {
            if let pages {
                try pictures(of: pages, to: target, format: format, name: isFolder ? name : nil)
            } else {
                try await write(url, to: target, format: format, progress: progress)
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        return target
    }

    private static func write(_ url: URL, to target: URL, format: ConversionFormat, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch format {
        case .pdf: try ConversionFormat.options(forExtension: url.pathExtension) == [.pdf] ? document(url, to: target) : page(of: url, to: target)
        case .jpg: try image(url, to: target, type: .jpeg)
        case .png: try image(url, to: target, type: .png)
        case .heic: try image(url, to: target, type: .heic)
        case .mp4: try await media(url, to: target, type: .mp4, preset: AVAssetExportPresetHighestQuality, progress: progress)
        case .m4a: try await media(url, to: target, type: .m4a, preset: AVAssetExportPresetAppleM4A, progress: progress)
        }
    }

    // MARK: PDF

    /// Pages as pictures at 200 dpi. With a `name`, `target` is a folder of numbered pictures.
    private static func pictures(of pdf: PDFDocument, to target: URL, format: ConversionFormat, name: String?) throws {
        if name != nil { try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false) }
        for index in 0..<pdf.pageCount {
            try autoreleasepool {
                guard let page = pdf.page(at: index) else { throw Failed() }
                var size = page.bounds(for: .cropBox).size
                if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
                // Posters would need gigabytes at 200 dpi.
                let scale = min(200 / 72, 8000 / max(size.width, size.height, 1))
                guard let context = CGContext(data: nil, width: max(1, Int(size.width * scale)), height: max(1, Int(size.height * scale)), bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failed() }
                context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
                context.scaleBy(x: scale, y: scale)
                page.draw(with: .cropBox, to: context)
                let file = name.map { target.appendingPathComponent("\($0) \(index + 1)").appendingPathExtension(format.rawValue) } ?? target
                let type: UTType = format == .png ? .png : .jpeg
                guard let picture = context.makeImage(),
                      let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil) else { throw Failed() }
                CGImageDestinationAddImage(destination, picture, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
                guard CGImageDestinationFinalize(destination) else { throw Failed() }
            }
        }
    }

    /// A picture on a page of its own shape, no longer than a sheet of A4.
    private static func page(of url: URL, to target: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              // A "thumbnail" at full size is how ImageIO turns photos the right way up.
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height),
              ] as CFDictionary) else { throw Failed() }
        let scale = min(1, 842 / CGFloat(max(picture.width, picture.height)))
        var box = CGRect(x: 0, y: 0, width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
        guard let context = CGContext(target as CFURL, mediaBox: &box, nil) else { throw Failed() }
        context.beginPDFPage(nil)
        context.draw(picture, in: box)
        context.endPDFPage()
        context.closePDF()
    }

    private static func document(_ url: URL, to target: URL) throws {
        var info: NSDictionary?
        let text: NSAttributedString
        if ["txt", "md"].contains(url.pathExtension.lowercased()) {
            let data = try Data(contentsOf: url)
            guard let plain = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw Failed() }
            text = NSAttributedString(string: plain, attributes: [.font: NSFont.systemFont(ofSize: 11)])
        } else {
            // macOS reads the words and tables of these but drops the pictures. Better to say so than to lose them quietly.
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            for pictures in ["word/media/", "Pictures/1", "{\\pict"] where data.range(of: Data(pictures.utf8)) != nil {
                throw Failed(reason: "Its pictures would be lost. Open it and choose Export as PDF instead.")
            }
            text = try NSAttributedString(url: url, options: [:], documentAttributes: &info)
        }
        guard text.length > 0 else { throw Failed(reason: "This document is empty.") }

        func number(_ key: NSAttributedString.DocumentAttributeKey) -> CGFloat { (info?[key.rawValue] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 72 }
        let paper = (info?[NSAttributedString.DocumentAttributeKey.paperSize.rawValue] as? NSValue)?.sizeValue ?? CGSize(width: 595, height: 842)
        let origin = CGPoint(x: number(.leftMargin), y: number(.topMargin))
        let body = CGSize(width: paper.width - origin.x - number(.rightMargin), height: paper.height - origin.y - number(.bottomMargin))
        guard body.width > 0, body.height > 0 else { throw Failed() }

        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var box = CGRect(origin: .zero, size: paper)
        guard let context = CGContext(target as CFURL, mediaBox: &box, nil) else { throw Failed() }
        let before = NSGraphicsContext.current
        defer { NSGraphicsContext.current = before }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        var end = 0
        repeat {
            let container = NSTextContainer(size: body)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let range = layout.glyphRange(for: container)
            guard range.length > 0 else { throw Failed() }
            context.beginPDFPage(nil)
            context.saveGState()
            context.translateBy(x: 0, y: paper.height)
            context.scaleBy(x: 1, y: -1)
            layout.drawBackground(forGlyphRange: range, at: origin)
            layout.drawGlyphs(forGlyphRange: range, at: origin)
            context.restoreGState()
            context.endPDFPage()
            end = NSMaxRange(range)
        } while end < layout.numberOfGlyphs
        context.closePDF()
    }

    // MARK: Pictures, films and sound

    private static func image(_ url: URL, to target: URL, type: UTType) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let destination = CGImageDestinationCreateWithURL(target as CFURL, type.identifier as CFString, 1, nil) else { throw Failed() }
        // Copying from the source keeps rotation, colour profile and dates.
        CGImageDestinationAddImageFromSource(destination, source, 0, [
            kCGImageDestinationLossyCompressionQuality: 0.9,
            kCGImageDestinationBackgroundColor: CGColor(red: 1, green: 1, blue: 1, alpha: 1),
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failed() }
    }

    private static func media(_ url: URL, to target: URL, type: AVFileType, preset: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: preset) else { throw Failed() }
        session.outputURL = target
        session.outputFileType = type
        let box = Unchecked(session)
        let watch = Task {
            while !Task.isCancelled {
                progress(Double(box.value.progress))
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        await session.export()
        watch.cancel()
        guard session.status == .completed else { throw session.error ?? Failed() }
    }
}

/// `progress` may be read from anywhere, which AVFoundation's headers don't say.
private struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
