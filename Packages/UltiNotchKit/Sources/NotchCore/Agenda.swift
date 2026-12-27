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

/// One of the Mac's calendars, for choosing which count.
public struct AgendaCalendar: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// Where it comes from, such as iCloud. Two accounts often both have a "Work".
    public var account: String
    public var isShown: Bool

    public init(id: String, name: String, account: String, isShown: Bool) {
        self.id = id
        self.name = name
        self.account = account
        self.isShown = isShown
    }
}

public enum Agenda {
    /// `lead` is how long before a meeting the island starts counting down.
    public static func startingSoon(_ events: [AgendaEvent], now: Date, lead: TimeInterval = 600) -> AgendaEvent? {
        events.filter { !$0.isAllDay && $0.start > now && $0.start.timeIntervalSince(now) <= lead }
            .min { $0.start < $1.start }
    }

    /// Next moment the answer above can change, so callers sleep instead of polling.
    public static func nextCheck(_ events: [AgendaEvent], now: Date, lead: TimeInterval = 600) -> Date? {
        events.filter { !$0.isAllDay }
            .flatMap { [$0.start.addingTimeInterval(-lead), $0.start, $0.end] }
            .filter { $0 > now }
            .min()
    }

    /// A minute into tomorrow. Asked of the calendar, because a day isn't always 24 hours.
    public static func nextDay(after now: Date, in calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        return (tomorrow ?? now.addingTimeInterval(86_400)).addingTimeInterval(60)
    }

    /// The meeting to join now, of those with a link in the next 12 hours: the one that's on,
    /// unless the next starts within ten minutes. With neither, the next one.
    public static func toJoin(_ events: [AgendaEvent], now: Date) -> AgendaEvent? {
        let ahead = events.filter { $0.joinURL != nil && !$0.isAllDay && $0.end > now && $0.start.timeIntervalSince(now) < 12 * 3600 }
        return ahead.filter { $0.start.timeIntervalSince(now) < 600 }.max { $0.start < $1.start } ?? ahead.min { $0.start < $1.start }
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
