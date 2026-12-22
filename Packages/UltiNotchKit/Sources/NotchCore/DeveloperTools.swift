import Foundation

/// A key combination that works in every app.
public struct Shortcut: Hashable, Sendable, Codable {
    /// Raw values are the ones macOS uses for hot keys.
    public struct Modifiers: OptionSet, Hashable, Sendable, Codable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1 << 8)
        public static let shift = Modifiers(rawValue: 1 << 9)
        public static let option = Modifiers(rawValue: 1 << 11)
        public static let control = Modifiers(rawValue: 1 << 12)
    }

    public var keyCode: UInt32
    public var modifiers: Modifiers
    /// What to call the key: "V", "Space", "←".
    public var key: String

    public init(_ keyCode: UInt32, _ modifiers: Modifiers, _ key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    public var label: String {
        [(Modifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")].filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }

    /// Shift alone, or nothing, would swallow ordinary typing.
    public var isUsable: Bool { !modifiers.isDisjoint(with: [.control, .option, .command]) }
}

/// How well something fits what was typed. Lower is better, nil is no match.
/// Every typed word has to start a word of the title or a keyword.
public func paletteRank(_ query: String, title: String, keywords: [String]) -> Int? {
    func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    let typed = words(query), titleWords = words(title), extra = keywords.flatMap(words)
    var rank = 0
    for (i, word) in typed.enumerated() {
        if let at = titleWords.firstIndex(where: { $0.hasPrefix(word) }) {
            rank += at == i ? 0 : 1
        } else if extra.contains(where: { $0.hasPrefix(word) }) {
            rank += 10
        } else {
            return nil
        }
    }
    return rank
}

/// Lays JSON out over several lines. Works on the text itself, so keys keep their order and
/// numbers stay exactly as written. Nil if it isn't valid JSON.
public func tidyJSON(_ text: String) -> String? {
    guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)), object is [Any] || object is [String: Any] else { return nil }
    var out = "", depth = 0, inString = false, isEscaped = false, justOpened = false
    func newLine() { out += "\n" + String(repeating: "  ", count: depth) }
    for c in text.unicodeScalars {
        if inString {
            out.unicodeScalars.append(c)
            if isEscaped { isEscaped = false } else if c == "\\" { isEscaped = true } else if c == "\"" { inString = false }
            continue
        }
        if c == " " || c == "\n" || c == "\r" || c == "\t" { continue }
        if c == "}" || c == "]" {
            depth -= 1
            if !justOpened { newLine() }
            justOpened = false
            out.unicodeScalars.append(c)
            continue
        }
        if justOpened { newLine() }
        justOpened = false
        out.unicodeScalars.append(c)
        switch c {
        case "\"": inString = true
        case "{", "[":
            depth += 1
            justOpened = true
        case ",": newLine()
        case ":": out += " "
        default: break
        }
    }
    return out
}

/// Something on this Mac that answers on a port, such as a dev server.
public struct LocalServer: Equatable, Sendable, Identifiable {
    public var pid: Int32
    public var port: Int
    public var command: String
    public var project: String
    public var id: String { "\(pid):\(port)" }

    public init(pid: Int32, port: Int, command: String, project: String) {
        self.pid = pid
        self.port = port
        self.command = command
        self.project = project
    }

    /// Reads `lsof -F pcn` for listening sockets and for working folders. Apps and system
    /// services work in "/", so having a real folder is what marks something the user started.
    public static func list(listening: String, folders: String) -> [LocalServer] {
        var folder: [Int32: String] = [:]
        read(folders) { pid, _, name in folder[pid] = name }
        var found: [LocalServer] = []
        read(listening) { pid, command, name in
            guard let port = name.split(separator: ":").last.flatMap({ Int($0) }), let path = folder[pid], path != "/" else { return }
            let server = LocalServer(pid: pid, port: port, command: command, project: (path as NSString).lastPathComponent)
            if !found.contains(server) { found.append(server) }
        }
        return found.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    private static func read(_ output: String, _ body: (Int32, String, String) -> Void) {
        var pid: Int32 = 0, command = ""
        for line in output.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = Int32(value) ?? 0
            case "c": command = value
            case "n": body(pid, command, value)
            default: break
            }
        }
    }
}
