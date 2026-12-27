import AppKit
import EventKit
import NotchCore

/// The reminders still to do, from Apple Reminders. Reads nothing until the user grants access.
@MainActor
public final class RemindersService: ServiceLifecycle {
    public static let key = ServiceKey<RemindersService>("reminders")

    public private(set) var items: [ReminderItem] = []
    public let changes = Broadcast<[ReminderItem]>()
    private let store = EKEventStore()
    private var token: NSObjectProtocol?

    public init() {}

    public var hasAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    public var wasDenied: Bool { [.denied, .restricted].contains(EKEventStore.authorizationStatus(for: .reminder)) }

    public func start() {
        token = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    public func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        items = []
    }

    public func requestAccess() async {
        if wasDenied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(url) }
            return
        }
        NSApp.activate()
        // EKEventStore is documented as safe to call from any thread.
        nonisolated(unsafe) let store = store
        _ = try? await store.requestFullAccessToReminders()
        reload()
    }

    public func reload() {
        guard hasAccess else { return }
        let toDo = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        // Answers on a thread of its own, where EKReminder has to stay.
        _ = store.fetchReminders(matching: toDo) { @Sendable [weak self] found in
            let items = (found ?? []).map { RemindersService.item($0) }
            Task { @MainActor [weak self] in self?.update(items) }
        }
    }

    /// False if there's no list to add it to, or macOS refused.
    public func add(_ item: ReminderItem) -> Bool {
        guard let list = store.defaultCalendarForNewReminders() else { return false }
        let reminder = EKReminder(eventStore: store)
        reminder.title = item.title
        reminder.calendar = list
        if let due = item.due {
            let parts: Set<Calendar.Component> = item.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            // Reminders only takes this calendar, whichever one the Mac uses.
            reminder.dueDateComponents = Calendar(identifier: .gregorian).dateComponents(parts, from: due)
            if item.hasTime { reminder.addAlarm(EKAlarm(absoluteDate: due)) }
        }
        return save(reminder)
    }

    /// False if macOS refused, for example in a list shared for reading only.
    public func complete(_ id: String) -> Bool {
        // Already gone: ticked off or deleted on another device.
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return true }
        reminder.isCompleted = true
        guard save(reminder) else { return false }
        update(items.filter { $0.id != id })
        return true
    }

    private func save(_ reminder: EKReminder) -> Bool {
        do { try store.save(reminder, commit: true) } catch {
            store.reset()
            return false
        }
        reload()
        return true
    }

    private func update(_ new: [ReminderItem]) {
        items = new
        changes.send(new)
    }

    private nonisolated static func item(_ reminder: EKReminder) -> ReminderItem {
        let due = reminder.dueDateComponents
        return ReminderItem(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled",
                            due: due.flatMap { Calendar(identifier: .gregorian).date(from: $0) }, hasTime: due?.hour != nil)
    }
}
