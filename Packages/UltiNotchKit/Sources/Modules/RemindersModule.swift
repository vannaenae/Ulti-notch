import AppKit
import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Apple Reminders: what's due, ticking it off, and adding one in plain words. Shares a page with the note.
@MainActor
@Observable
public final class RemindersModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.reminders",
        name: "Reminders",
        summary: "What's due in Apple Reminders. Tick it off, or add one in plain words.",
        symbolName: "checklist",
        surfaces: [.shelfWidget],
        permissions: [PermissionRequirement(.reminders, reason: "Show your reminders, tick them off and add new ones.", isRequired: false)],
        services: [RemindersService.key.name],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { RemindersModule() }
    }

    public internal(set) var items: [ReminderItem] = []
    public internal(set) var hasAccess = false
    public private(set) var wasDenied = false
    /// What's typed so far. Kept here so it's still there if the notch closes.
    var draft = ""
    var notice: String?
    /// Ticked a moment ago. Reminders hears of it once the time to change your mind is over.
    private(set) var ticked: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var service: RemindersService?
    @ObservationIgnored private var subscription: Int?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        guard let service = context.acquire(RemindersService.key) else { return }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.items)
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishAll() }
        }
    }

    public func deactivate() async {
        finishAll()
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        if let subscription { service?.changes.unsubscribe(subscription) }
        subscription = nil
        service = nil
    }

    func requestAccess() {
        Task {
            await service?.requestAccess()
            update(service?.items ?? [])
        }
    }

    func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if service?.add(Reminders.parse(text)) == true {
            draft = ""
            notice = nil
        } else {
            notice = "Couldn't add it. Check there's a list in the Reminders app."
        }
    }

    /// Ticks one off. The same again within four seconds takes it back.
    func toggle(_ item: ReminderItem) {
        notice = nil
        if let waiting = ticked.removeValue(forKey: item.id) { return waiting.cancel() }
        ticked[item.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.finish(item.id)
        }
    }

    private func finish(_ id: String) {
        ticked.removeValue(forKey: id)?.cancel()
        if service?.complete(id) == false { notice = "Reminders wouldn't let UltiNotch tick that off." }
    }

    private func finishAll() {
        for id in Array(ticked.keys) { finish(id) }
    }

    private func update(_ new: [ReminderItem]) {
        items = new
        hasAccess = service?.hasAccess ?? false
        wasDenied = service?.wasDenied ?? false
    }

    public func shelfWidgetView() -> AnyView? { AnyView(RemindersView(module: self)) }
}

struct RemindersView: View {
    @Bindable var module: RemindersModule

    var body: some View {
        if module.hasAccess {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    TextField("Add one, like call mum fri 3pm", text: $module.draft).textFieldStyle(.plain).font(.system(size: 11))
                        .onSubmit { module.add() }
                        .accessibilityLabel("Add a reminder")
                }
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(.white.opacity(0.09)))
                if let notice = module.notice { Text(notice).font(.system(size: 9.5)).foregroundStyle(.orange).lineLimit(2) }
                if module.items.isEmpty {
                    Text("Nothing to do").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let now = Date()
                    ScrollView(showsIndicators: false) {
                        // Lazy: some people keep hundreds.
                        LazyVStack(spacing: 3) {
                            ForEach(Reminders.sorted(module.items, now: now)) { row($0, now) }
                        }
                    }
                }
            }
        } else {
            Button(module.wasDenied ? "Allow in System Settings" : "Show my reminders") { module.requestAccess() }
                .buttonStyle(PillStyle())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ item: ReminderItem, _ now: Date) -> some View {
        let isTicked = module.ticked[item.id] != nil
        return HStack(spacing: 6) {
            Button { module.toggle(item) } label: {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13)).foregroundStyle(isTicked ? Color.islandAccent : .white.opacity(0.5))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(isTicked ? "Undo \(item.title)" : "Tick off \(item.title)")
            Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1).strikethrough(isTicked).opacity(isTicked ? 0.5 : 1)
                .help(item.title)
            Spacer(minLength: 2)
            if let due = item.due {
                Text(Self.name(due, hasTime: item.hasTime)).font(.system(size: 9.5)).lineLimit(1).fixedSize()
                    .foregroundStyle(item.isOverdue(at: now) && !isTicked ? Color.orange : .white.opacity(0.5))
                    .help(due.formatted(date: .complete, time: item.hasTime ? .shortened : .omitted))
            }
        }
    }

    /// The time for today's, the day for the others: pointing at it says both.
    private static func name(_ due: Date, hasTime: Bool) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(due) { return hasTime ? due.formatted(date: .omitted, time: .shortened) : "Today" }
        if calendar.isDateInYesterday(due) { return "Yesterday" }
        if calendar.isDateInTomorrow(due) { return "Tomorrow" }
        return due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
