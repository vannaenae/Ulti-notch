import Foundation

/// What a file can become. Only formats macOS writes by itself, so no bundled converters.
public enum ConversionFormat: String, CaseIterable, Sendable, Identifiable {
    case jpg, png, heic, pdf, mp4, m4a
    public var id: String { rawValue }
    public var label: String { rawValue.uppercased() }

    public static func options(forExtension ext: String) -> [ConversionFormat] {
        let ext = ext.lowercased()
        switch ext {
        case "png", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp", "avif", "jpg", "jpeg":
            return [.jpg, .png, .heic, .pdf].filter { $0.rawValue != ext && !($0 == .jpg && ext == "jpeg") }
        case "pdf": return [.jpg, .png]
        case "docx", "rtf", "odt", "txt", "md": return [.pdf]
        case "mov", "mp4", "m4v": return [.mp4, .m4a].filter { $0.rawValue != ext }
        case "wav", "aif", "aiff", "caf", "mp3", "flac": return [.m4a]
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

    /// Every format at least one of these can become, with the files that can. Most files first.
    public static func choices(for urls: [URL]) -> [(format: ConversionFormat, files: [URL])] {
        let choices = allCases.map { format in (format: format, files: urls.filter { options(forExtension: $0.pathExtension).contains(format) }) }.filter { !$0.files.isEmpty }
        return choices.enumerated().sorted { ($1.element.files.count, $0.offset) < ($0.element.files.count, $1.offset) }.map(\.element)
    }

    /// Why these files can't be converted together, or nil if they can.
    public static func problem(with urls: [URL]) -> String? {
        guard common(to: urls).isEmpty else { return nil }
        guard let odd = urls.first(where: { options(forExtension: $0.pathExtension).isEmpty }) else { return "Convert these one kind at a time" }
        return odd.pathExtension.isEmpty ? "Can't convert \(odd.lastPathComponent)" : "Can't convert \(odd.pathExtension.uppercased()) files"
    }
}

/// Several files turned into one format, one after the other. One that fails doesn't stop the rest.
public struct ConversionBatch: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case waiting, converting
        /// The new file's name.
        case done(String)
        /// What went wrong and what to do, in plain words.
        case failed(String)
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: Int
        public let name: String
        public internal(set) var outcome = Outcome.waiting
    }

    public let format: ConversionFormat
    public private(set) var entries: [Entry]
    /// How far the current file is. Only films and sound tell.
    public private(set) var part = 0.0

    public init(_ urls: [URL], to format: ConversionFormat) {
        self.format = format
        entries = urls.enumerated().map { Entry(id: $0.offset, name: $0.element.lastPathComponent) }
    }

    public mutating func start(_ i: Int) { entries[i].outcome = .converting; part = 0 }
    public mutating func progress(_ fraction: Double) { part = max(part, min(1, fraction)) }
    public mutating func finish(_ i: Int, _ outcome: Outcome) { entries[i].outcome = outcome; part = 0 }

    public var failures: [Entry] { entries.filter { if case .failed = $0.outcome { true } else { false } } }
    public var finished: Int { entries.count { $0.outcome != .waiting && $0.outcome != .converting } }
    public var isDone: Bool { finished == entries.count }
    public var current: Entry? { entries.first { $0.outcome == .converting } }
    /// Files finished and, where it's known, the part of this one.
    public var fraction: Double { entries.isEmpty ? 1 : (Double(finished) + part) / Double(entries.count) }

    /// The stage, short enough for beside the camera.
    public var stage: String { entries.count == 1 ? "Converting to \(format.label)" : "Converting \(min(finished + 1, entries.count)) of \(entries.count)" }

    /// How it went, once it's done.
    public var summary: String {
        let failed = failures.count, good = entries.count - failed
        if entries.count == 1, let only = entries.first {
            if case .done(let name) = only.outcome { return "\(name) is ready" }
            return "Couldn't convert \(only.name)"
        }
        if failed == 0 { return "\(good) files converted" }
        return good == 0 ? "None of the \(failed) files could be converted" : "\(good) converted, \(failed) failed"
    }
}

/// Why a conversion failed and what to do about it. The error's own text is for programmers.
public enum ConversionProblem {
    public static func words(isThere: Bool, isReadable: Bool, canSave: Bool, freeSpace: Int?, isProtected: Bool = false) -> String {
        if !isThere { return "It was moved or deleted. Add it again." }
        if !isReadable { return "UltiNotch isn't allowed to read it. Copy it to another folder and add the copy." }
        if !canSave { return "UltiNotch can't save in its folder. Copy it to another folder and add the copy." }
        if let freeSpace, freeSpace < 50_000_000 { return "Your disk is full. Make some room and try again." }
        if isProtected { return "It's copy-protected, so it can't be converted." }
        return "This Mac couldn't read it. Open it to check it isn't damaged."
    }
}

/// What the tray holds at most. Beyond this nobody finds anything in it.
public enum TrayLimit {
    public static let files = 50

    /// What fits of the new ones.
    public static func fitting(_ new: [URL], into items: [URL]) -> [URL] {
        var seen = Set(items)
        return Array(new.filter { $0.isFileURL && seen.insert($0).inserted }.prefix(max(0, files - items.count)))
    }
}
