import Foundation

public struct AgendaEvent: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var joinURL: URL?
    /// Calendar colour, 0...1 components.
    public var color: [Double]

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, joinURL: URL? = nil, color: [Double] = [0.4, 0.6, 1]) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.joinURL = joinURL
        self.color = color
    }
}

public enum Agenda {
    /// How long before a meeting the island starts counting down.
    public static let leadTime: TimeInterval = 10 * 60

    public static func startingSoon(_ events: [AgendaEvent], now: Date) -> AgendaEvent? {
        events.filter { !$0.isAllDay && $0.start > now && $0.start.timeIntervalSince(now) <= leadTime }
            .min { $0.start < $1.start }
    }

    /// Next moment the answer above can change, so callers sleep instead of polling.
    public static func nextCheck(_ events: [AgendaEvent], now: Date) -> Date? {
        events.filter { !$0.isAllDay }
            .flatMap { [$0.start.addingTimeInterval(-leadTime), $0.start, $0.end] }
            .filter { $0 > now }
            .min()
    }

    /// First Zoom, Meet, Teams or Webex link in an event's fields.
    public static func joinURL(in fields: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com"]
        for text in fields.compactMap({ $0 }) {
            let pattern = #"https://[^\s<>"')\]]+"#
            var search = text.startIndex..<text.endIndex
            while let range = text.range(of: pattern, options: .regularExpression, range: search) {
                if let url = URL(string: String(text[range])), let host = url.host?.lowercased(),
                   hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return url
                }
                search = range.upperBound..<text.endIndex
            }
        }
        return nil
    }
}
