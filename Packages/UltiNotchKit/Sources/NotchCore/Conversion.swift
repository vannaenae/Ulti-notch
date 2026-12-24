import Foundation

/// What a file can become. Only formats macOS writes by itself, so no bundled converters.
public enum ConversionFormat: String, CaseIterable, Sendable, Identifiable {
    case jpg, png, heic, pdf, mp4, m4a
    public var id: String { rawValue }
    public var label: String { rawValue.uppercased() }

    public static func options(forExtension ext: String) -> [ConversionFormat] {
        let ext = ext.lowercased()
        switch ext {
        case "png", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp", "jpg", "jpeg":
            return [.jpg, .png, .heic, .pdf].filter { $0.rawValue != ext && !($0 == .jpg && ext == "jpeg") }
        case "pdf": return [.jpg, .png]
        case "docx", "rtf", "odt", "txt", "md": return [.pdf]
        case "mov", "mp4", "m4v": return [.mp4, .m4a].filter { $0.rawValue != ext }
        case "wav", "aif", "aiff", "caf", "mp3": return [.m4a]
        default: return []
        }
    }

    /// Formats every one of these files can become.
    public static func common(to urls: [URL]) -> [ConversionFormat] {
        guard let first = urls.first else { return [] }
        return options(forExtension: first.pathExtension).filter { f in
            urls.allSatisfy { options(forExtension: $0.pathExtension).contains(f) }
        }
    }

    /// Why these files can't be converted together, or nil if they can.
    public static func problem(with urls: [URL]) -> String? {
        guard common(to: urls).isEmpty else { return nil }
        guard let odd = urls.first(where: { options(forExtension: $0.pathExtension).isEmpty }) else { return "Convert these one kind at a time" }
        return odd.pathExtension.isEmpty ? "Can't convert \(odd.lastPathComponent)" : "Can't convert \(odd.pathExtension.uppercased()) files"
    }
}
