import AVFoundation
import ImageIO
import NotchCore
import UniformTypeIdentifiers

/// Converts files with what macOS ships. The original is never changed.
public enum FileConverter {
    public struct Failed: Error {}

    public static func convert(_ url: URL, to format: ConversionFormat) async throws -> URL {
        let target = FileActions.uniqueURL(FileActions.resultFolder(for: url)
            .appendingPathComponent(url.deletingPathExtension().lastPathComponent).appendingPathExtension(format.rawValue))
        switch format {
        case .jpg: try image(url, to: target, type: .jpeg)
        case .png: try image(url, to: target, type: .png)
        case .heic: try image(url, to: target, type: .heic)
        case .mp4: try await media(url, to: target, type: .mp4, preset: AVAssetExportPresetHighestQuality)
        case .m4a: try await media(url, to: target, type: .m4a, preset: AVAssetExportPresetAppleM4A)
        }
        return target
    }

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

    private static func media(_ url: URL, to target: URL, type: AVFileType, preset: String) async throws {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: preset) else { throw Failed() }
        session.outputURL = target
        session.outputFileType = type
        await session.export()
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: target)
            throw session.error ?? Failed()
        }
    }
}
