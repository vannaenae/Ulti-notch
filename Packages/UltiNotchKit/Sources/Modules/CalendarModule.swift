import AppKit
import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Week strip, today's agenda, and a countdown with a Join button before meetings.
@MainActor
@Observable
public final class CalendarModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.calendar",
        name: "Calendar",
        summary: "Your day at a glance, and a countdown before each meeting.",
        symbolName: "calendar",
        commands: [CommandDescriptor(id: "join", title: "Join next meeting", keywords: ["call", "video", "link"], symbolName: "video.fill")],
        permissions: [PermissionRequirement(.calendars, reason: "Show your events and count down to meetings.", isRequired: false)],
        services: [CalendarService.key.name],
        defaultPriority: .high,
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { CalendarModule() }
    }

    /// Minutes of countdown before a meeting.
    static let lead = NumberSetting("calendar.leadMinutes", 10)
    /// On unless the user says otherwise: the notch shows up in every screen share.
    static let hidesNames = NumberSetting("calendar.hidesNames", 1)
    /// The user asked to see the names, until the page closes.
    var revealsNames = false
    @ObservationIgnored private var usedLead = 0
    @ObservationIgnored private var hidNames = true
    @ObservationIgnored private var settings: SettingsObserver?

    public internal(set) var events: [AgendaEvent] = []
    public internal(set) var hasAccess = false
    public private(set) var wasDenied = false
    public var selectedDay = Calendar.current.startOfDay(for: Date())
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: CalendarService?
    @ObservationIgnored private var subscription: Int?
    @ObservationIgnored private var wake: Task<Void, Never>?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(CalendarService.key) else { return }
        self.service = service
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.events)
        settings = SettingsObserver { [weak self] in
            if let self, usedLead != Self.lead.value || hidNames != (Self.hidesNames.value != 0) { refreshCountdown() }
        }
    }

    public func deactivate() async {
        settings = nil
        wake?.cancel()
        if let subscription { service?.changes.unsubscribe(subscription) }
        subscription = nil
        service = nil
        context = nil
    }

    public func requestAccess() {
        Task {
            await service?.requestAccess()
            update(service?.events ?? [])
        }
    }

    public func perform(command id: String) async {
        guard id == "join" else { return }
        guard hasAccess else { return requestAccess() }
        if let url = Agenda.toJoin(events, now: Date())?.joinURL {
            NSWorkspace.shared.open(url)
        } else {
            let text = "No meeting to join soon"
            context?.publish(key: "join", content: ActivityContent(leading: .symbol("calendar"), trailing: .none, accessibilityLabel: text, headline: text),
                             lifetime: .transient(seconds: 2.5), requestsPeek: true)
        }
    }

    func events(on day: Date) -> [AgendaEvent] {
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return [] }
        return events.filter { $0.start < end && $0.end > day }
    }

    private func update(_ new: [AgendaEvent]) {
        events = new
        hasAccess = service?.hasAccess ?? false
        wasDenied = service?.wasDenied ?? false
        refreshCountdown()
    }

    private func refreshCountdown() {
        wake?.cancel()
        guard let context else { return }
        let now = Date()
        usedLead = Self.lead.value
        hidNames = Self.hidesNames.value != 0
        let lead = Double(usedLead) * 60
        if let next = Agenda.startingSoon(events, now: now, lead: lead) {
            context.publish(
                key: "next",
                content: ActivityContent(
                    leading: .symbol(next.joinURL == nil ? "calendar" : "video.fill", tint: .positive),
                    trailing: .countdown(to: next.start, tint: .positive),
                    accessibilityLabel: "\(hidNames ? "Your next event" : next.title) starts soon",
                    headline: hidNames ? "Your next event is soon" : next.title
                ),
                requestsPeek: true
            )
        } else {
            context.withdraw(key: "next")
        }
        let today = Calendar.current.startOfDay(for: now)
        if selectedDay < today { selectedDay = today }
        let midnight = Agenda.nextDay(after: now)
        let next = min(Agenda.nextCheck(events, now: now, lead: lead) ?? midnight, midnight)
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSince(now) + 0.5))
            guard !Task.isCancelled, let self else { return }
            service?.reload()
            refreshCountdown()
        }
    }
}

struct CalendarView: View {
    let module: CalendarModule
    @Environment(\.openURL) private var openURL
    @AppStorage(CalendarModule.hidesNames.key) private var hidesNames = true

    private var week: [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                ForEach(week, id: \.self) { day in
                    let isSelected = day == module.selectedDay
                    Button { module.selectedDay = day } label: {
                        VStack(spacing: 1) {
                            Text(day.formatted(.dateTime.weekday(.narrow))).font(.system(size: 9, weight: .medium)).opacity(0.55)
                            Text(day.formatted(.dateTime.day())).font(.system(size: 10.5, weight: isSelected ? .bold : .medium)).monospacedDigit()
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(isSelected ? Color.islandAccent : .clear))
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                }
                if hidesNames, module.hasAccess {
                    Button { module.revealsNames.toggle() } label: {
                        Image(systemName: module.revealsNames ? "eye" : "eye.slash").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.55))
                            .frame(width: 16, height: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help(module.revealsNames ? "Hide event names" : "Show event names until the notch closes")
                    .accessibilityLabel(module.revealsNames ? "Hide event names" : "Show event names")
                }
            }
            if !module.hasAccess {
                Button(module.wasDenied ? "Allow in System Settings" : "Show my events") { module.requestAccess() }
                    .buttonStyle(PillStyle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let events = module.events(on: module.selectedDay)
                if events.isEmpty {
                    Text("Nothing scheduled").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 5) {
                            ForEach(events) { row($0) }
                        }
                    }
                }
            }
        }
        .onDisappear { module.revealsNames = false }
    }

    /// "10:30", and how long until then in the last hour.
    static func time(_ event: AgendaEvent, now: Date) -> String {
        if event.isAllDay { return "All day" }
        let time = event.start.formatted(date: .omitted, time: .shortened), left = event.start.timeIntervalSince(now)
        return left > 0 && left < 3600 ? "\(time), in \(ClaudeUsage.countdown(to: event.start, now: now))" : time
    }

    private func row(_ event: AgendaEvent) -> some View {
        HStack(spacing: 7) {
            Capsule().fill(Color(red: event.color[0], green: event.color[1], blue: event.color[2])).frame(width: 3, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(hidesNames && !module.revealsNames ? "Busy" : event.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                TimelineView(.everyMinute) { context in
                    Text(Self.time(event, now: context.date)).lineLimit(1)
                }
                .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 2)
            if let url = event.joinURL, event.end > Date() {
                Button("Join") { openURL(url) }.buttonStyle(PillStyle(tint: .green.opacity(0.75)))
            }
        }
        .opacity(event.end < Date() ? 0.45 : 1)
    }
}
