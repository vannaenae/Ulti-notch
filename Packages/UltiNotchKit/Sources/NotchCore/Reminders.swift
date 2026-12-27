import Foundation

/// One of the user's Apple Reminders. Without an id it isn't saved yet.
public struct ReminderItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var due: Date?
    /// Whether it's due at a time, or just on that day.
    public var hasTime: Bool

    public init(id: String = "", title: String, due: Date? = nil, hasTime: Bool = false) {
        self.id = id
        self.title = title
        self.due = due
        self.hasTime = hasTime
    }

    public func isOverdue(at now: Date) -> Bool {
        guard let due else { return false }
        return due < (hasTime ? now : Calendar.current.startOfDay(for: now))
    }
}

public enum Reminders {
    /// Overdue first, then by day, and the ones without a day last.
    public static func sorted(_ items: [ReminderItem], now: Date) -> [ReminderItem] {
        func place(_ item: ReminderItem) -> (Int, Date, String) { (item.isOverdue(at: now) ? 0 : 1, item.due ?? .distantFuture, item.title) }
        return items.sorted { place($0) < place($1) }
    }

    /// "Call dentist fri 3pm" becomes "Call dentist", due on Friday at three. Words without a day or
    /// a time in them are the title as they are.
    /// ponytail: reads the first date it finds, the way macOS understands dates. Repeats would need their own words.
    public static func parse(_ text: String, now: Date = Date()) -> ReminderItem {
        let calendar = Calendar.current
        let words = withWholeDays(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.firstMatch(in: words, options: [], range: NSRange(words.startIndex..., in: words)),
              let range = Range(match.range, in: words), let date = match.date else { return ReminderItem(title: text) }

        let when = words[range].lowercased()
        // macOS picks an hour even when nobody typed one, so ask the words.
        let hasTime = when.range(of: #"\d\s*[ap]\.?m\b|\d:\d\d|\bat \d|o.clock|\b(noon|midday|midnight|morning|afternoon|evening|night|tonight|hours?|min(ute)?s?)\b"#, options: .regularExpression) != nil
        var due = hasTime ? date : calendar.startOfDay(for: date)
        // "3pm" said at five is tomorrow's, and "fri 3pm" is next week's. "Tonight" stays today's, even late.
        if hasTime, due < now, calendar.isDate(due, inSameDayAs: now), !when.contains("today"), !when.contains("tonight") {
            let isWeekday = when.range(of: #"\b(mon|tue|wed|thu|fri|sat|sun)"#, options: .regularExpression) != nil
            due = calendar.date(byAdding: .day, value: isWeekday ? 7 : 1, to: due) ?? due
        }

        // "Pay rent by" Friday. But "turn the heating on" tomorrow keeps its "on".
        let joiners = when.hasPrefix("to") ? "at|by|due" : "on|at|by|due"
        let before = words[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "(^|\\s+)(\(joiners))$", with: "", options: [.regularExpression, .caseInsensitive])
        let after = words[range.upperBound...].trimmingCharacters(in: .whitespaces)
        let title = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        return ReminderItem(title: title.isEmpty ? text : title, due: due, hasTime: hasTime)
    }

    /// "fri" as "Friday", which macOS is surer about. Only at the end or before a time: "sat nav" isn't a day.
    private static func withWholeDays(_ text: String) -> String {
        let pattern = #"\b(mon|tues?|wed|thu(rs?)?|fri|sat|sun)\b(?=\s*$|\s+(at\s+)?(\d|noon|midday|midnight|morning|afternoon|evening|night))"#
        let days = ["mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"]
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
              let day = days[String(text[range].lowercased().prefix(3))] else { return text }
        return text.replacingCharacters(in: range, with: day)
    }
}
