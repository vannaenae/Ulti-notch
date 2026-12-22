import Foundation

/// A meeting from Granola, and the pieces needed to read its replies.
public struct MeetingNote: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var date: Date?

    public init(id: String, title: String, date: Date?) {
        self.id = id
        self.title = title
        self.date = date
    }

    /// Reads the `<meeting id="…" title="…" meeting_at="…">` tags of a reply.
    public static func list(from reply: String) -> [MeetingNote] {
        matches(#"<meeting (id="[^>]*)>"#, in: reply).compactMap { tag in
            guard let id = attribute("id", in: tag) else { return nil }
            let title = attribute("title", in: tag) ?? ""
            return MeetingNote(id: id, title: title.isEmpty ? "Untitled meeting" : title,
                               date: attribute("meeting_at", in: tag).flatMap(parseDate))
        }
    }

    /// The summary of one meeting as lines ready to show.
    public static func lines(from reply: String) -> [NoteLine] {
        guard let start = reply.range(of: "<summary>"),
              let end = reply.range(of: "</summary>", range: start.upperBound..<reply.endIndex) else { return [] }
        return NoteLine.parse(unescape(String(reply[start.upperBound..<end.lowerBound])))
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: text)
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        matches("(?:^|\\s)\(name)=\"([^\"]*)\"", in: tag).first.map(unescape)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    private static func unescape(_ text: String) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}

public struct NoteLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case heading, bullet(level: Int), text }
    public var kind: Kind
    public var text: String

    public init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }

    static func parse(_ markdown: String) -> [NoteLine] {
        markdown.split(whereSeparator: \.isNewline).compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            let plain = { (s: Substring) in s.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces) }
            if trimmed.hasPrefix("#") { return NoteLine(.heading, plain(trimmed.drop { $0 == "#" })) }
            let level = min(2, raw.prefix { $0 == " " }.count / 2)
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") { return NoteLine(.bullet(level: level), plain(trimmed.dropFirst(2))) }
            return NoteLine(.text, plain(trimmed[...]))
        }
    }
}

/// A reply from an MCP server is either plain JSON or a stream of "data:" lines.
public enum MCPReply {
    public struct Failure: Error, Equatable { public let message: String }

    /// The text of the tool result with this request id.
    public static func text(from body: Data, id: Int) throws -> String {
        guard let reply = object(from: body, id: id) else { throw Failure(message: "Unreadable reply") }
        if let error = reply["error"] as? [String: Any] { throw Failure(message: error["message"] as? String ?? "Error") }
        let result = reply["result"] as? [String: Any]
        let text = (result?["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
        if result?["isError"] as? Bool == true { throw Failure(message: text) }
        return text
    }

    static func object(from body: Data, id: Int) -> [String: Any]? {
        let isReply = { (o: [String: Any]?) in (o?["id"] as? NSNumber)?.intValue == id }
        if let whole = try? JSONSerialization.jsonObject(with: body) as? [String: Any], isReply(whole) { return whole }
        for line in String(decoding: body, as: UTF8.self).split(whereSeparator: \.isNewline) where line.hasPrefix("data:") {
            let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
            if isReply(event) { return event }
        }
        return nil
    }
}
