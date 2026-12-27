import AppKit
import EventKit
import NotchCore

/// Today's and upcoming events. Reads nothing until the user grants access.
@MainActor
public final class CalendarService: ServiceLifecycle {
    public static let key = ServiceKey<CalendarService>("calendar")

    public private(set) var events: [AgendaEvent] = []
    public let changes = Broadcast<[AgendaEvent]>()
    private let store = EKEventStore()
    private var token: NSObjectProtocol?

    public init() {}

    public var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    public var wasDenied: Bool { [.denied, .restricted].contains(EKEventStore.authorizationStatus(for: .event)) }

    public func start() {
        token = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    public func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        events = []
    }

    public func requestAccess() async {
        if wasDenied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
            return
        }
        NSApp.activate()
        // EKEventStore is documented as safe to call from any thread.
        nonisolated(unsafe) let store = store
        _ = try? await store.requestFullAccessToEvents()
        reload()
    }

    // ponytail: macOS can give a calendar a new ID after a full sync, and then it shows again. Match on name and account if people notice.
    private static let hiddenKey = "calendar.hidden"
    private var hidden: Set<String> { Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []) }

    public var calendars: [AgendaCalendar] {
        guard hasAccess else { return [] }
        let hidden = hidden
        return store.calendars(for: .event)
            .map { AgendaCalendar(id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title ?? "", isShown: !hidden.contains($0.calendarIdentifier)) }
            .sorted { ($0.account, $0.name) < ($1.account, $1.name) }
    }

    public func setShown(_ isShown: Bool, _ id: String) {
        let new = isShown ? hidden.subtracting([id]) : hidden.union([id])
        UserDefaults.standard.set(Array(new), forKey: Self.hiddenKey)
        reload()
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    /// Loads one week from the start of today.
    public func reload() {
        guard hasAccess else { return }
        let start = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return }
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        let hidden = hidden
        let wanted = found.filter { !hidden.contains($0.calendar?.calendarIdentifier ?? "") && !Self.isDeclined($0) }
        events = wanted.map { e in
            let rgb = e.calendar?.color.usingColorSpace(.sRGB)
            return AgendaEvent(
                id: "\(e.eventIdentifier ?? "")-\(e.startDate.timeIntervalSince1970)",
                title: e.title ?? "Untitled",
                start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                joinURL: Agenda.joinURL(in: [e.url?.absoluteString, e.location, e.notes]),
                color: rgb.map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map(Double.init) } ?? [0.4, 0.6, 1]
            )
        }.sorted { $0.start < $1.start }
        changes.send(events)
    }
}
