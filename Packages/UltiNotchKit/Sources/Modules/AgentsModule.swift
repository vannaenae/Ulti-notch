import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Claude Code and Codex in the notch: who's working, who's finished, and who needs a yes or no.
@MainActor
@Observable
public final class AgentsModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.agents",
        name: "AI Coding",
        summary: "Shows when Claude Code or Codex is working, done, or waiting for you. Approve from the notch.",
        symbolName: "terminal.fill",
        surfaces: [.compact, .expanded],
        services: [AgentService.key.name]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { AgentsModule() }
    }

    var board = AgentBoard()
    /// Tools on this Mac, and whether they report here.
    var tools: [AgentTool: Bool] = [:]
    var notice: String?
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: AgentService?
    @ObservationIgnored private var subscriptions: (Int, Int)?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(AgentService.key) else { return }
        self.service = service
        subscriptions = (service.messages.subscribe { [weak self] in self?.hear($0) },
                         service.appChanges.subscribe { [weak self] in self?.switched(to: $0) })
        refreshTools()
    }

    public func deactivate() async {
        if let subscriptions {
            service?.messages.unsubscribe(subscriptions.0)
            service?.appChanges.unsubscribe(subscriptions.1)
        }
        subscriptions = nil
        service = nil
        context = nil
        board = AgentBoard()
    }

    public func expandedView() -> AnyView? { AnyView(AgentsView(module: self)) }

    /// Open the notch on this page.
    public var needsAnswer: Bool { currentRequest != nil }

    var currentRequest: (session: AgentSession, request: AgentRequest)? {
        for session in board.sessions { if let first = session.requests.first { return (session, first) } }
        return nil
    }

    // MARK: Hearing

    private func hear(_ message: AgentService.Message) {
        switch message {
        case .hungUp(let request):
            board.close(request)
        case .event(let event, let request):
            for id in board.handle(event, request: request) { service?.answer(id, .askInTerminal) }
            let front = AgentService.frontApp
            if let front { board.markSeen(app: front) }
            if let session = board.sessions.first(where: { $0.id == event.session }), front == nil || session.app != front { announce(event, session) }
        }
        publish()
    }

    private func switched(to app: String) {
        guard needsAnswer else { return }
        board.markSeen(app: app)
        publish()
    }

    /// Only when the user is looking at something else.
    private func announce(_ event: AgentEvent, _ session: AgentSession) {
        let isDone = event.name == "Stop"
        guard isDone || (event.name == "PermissionRequest" && session.status == .asking) else { return }
        let text = "\(session.project) \(isDone ? "is done" : "has a question")"
        let icon = isDone ? Glyph.symbol("checkmark", tint: .positive) : .symbol("questionmark", tint: .warning)
        context?.publish(key: "news", content: ActivityContent(leading: .symbol("terminal.fill"), trailing: icon, accessibilityLabel: text, headline: text),
                         priority: .high, lifetime: .transient(seconds: 5), requestsPeek: true)
    }

    private func publish() {
        let unseen = board.sessions.lazy.compactMap { s in s.requests.first { !$0.isSeen }.map { (s, $0) } }.first
        if let (session, request) = unseen {
            context?.publish(key: "ask", content: Self.asking(session, request), priority: .critical, requestsPeek: true)
        } else {
            context?.withdraw(key: "ask")
        }
        let working = board.sessions.count { $0.status == .working }
        if working > 0 {
            // Low, so music keeps its place. Ends by itself if a tool was killed mid-task.
            context?.publish(key: "work", content: ActivityContent(
                leading: .symbol("terminal.fill"), trailing: working > 1 ? .text("\(working)") : .symbol("ellipsis", tint: .secondary),
                accessibilityLabel: "\(working) coding \(working == 1 ? "session" : "sessions") working"), priority: .low, lifetime: .transient(seconds: 1800))
        } else {
            context?.withdraw(key: "work")
        }
    }

    static func asking(_ session: AgentSession, _ request: AgentRequest) -> ActivityContent {
        let text = "\(session.project) \(request.verb) \(request.detail.prefix { !$0.isNewline })"
        return ActivityContent(leading: .symbol("terminal.fill", tint: .warning), trailing: .symbol("hand.raised.fill", tint: .warning),
                               accessibilityLabel: text, headline: text)
    }

    // MARK: Doing

    func answer(_ request: AgentRequest, in session: AgentSession, _ answer: AgentAnswer) {
        service?.answer(request.id, answer)
        board.close(request.id)
        publish()
        if case .askInTerminal = answer { open(session) }
    }

    func open(_ session: AgentSession) {
        if let app = session.app { AgentService.open(app: app) }
    }

    func refreshTools() {
        guard let service else { return }
        tools = AgentTool.allCases.filter(service.isInstalled).reduce(into: [:]) { $0[$1] = service.isConnected($1) }
    }

    func setConnected(_ on: Bool, _ tool: AgentTool) {
        do {
            try service?.setConnected(on, tool)
            notice = !on ? nil : tool == .codex ? "In Codex, type /hooks and trust the new hooks." : "Connected. Your next message in Claude Code shows up here."
        } catch {
            notice = "Couldn't read ~/\(tool.settingsPath), so nothing was changed."
        }
        refreshTools()
    }
}

struct AgentsView: View {
    let module: AgentsModule

    var body: some View {
        Group {
            if let (session, request) = module.currentRequest {
                RequestCard(module: module, session: session, request: request).id(request.id)
            } else if module.board.sessions.isEmpty {
                connect
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) { ForEach(module.board.sessions) { row($0) } }
                }
            }
        }
        .onAppear { module.refreshTools() }
    }

    private var connect: some View {
        VStack(spacing: 9) {
            Text(module.notice ?? (module.tools.isEmpty ? "Install Claude Code or Codex, then connect it here" : module.tools.values.contains(true) ? "Nothing running right now" : "See your coding sessions here, and approve without switching windows"))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                ForEach(AgentTool.allCases.filter { module.tools[$0] != nil }, id: \.self) { tool in
                    let isOn = module.tools[tool] == true
                    Button(isOn ? "Disconnect \(tool.name)" : "Connect \(tool.name)") { module.setConnected(!isOn, tool) }
                        .buttonStyle(PillStyle(tint: isOn ? .white.opacity(0.14) : .accentColor))
                        .help(isOn ? "Takes Ulti Notch out of ~/\(tool.settingsPath)" : "Adds Ulti Notch to ~/\(tool.settingsPath) and keeps a copy of the old file")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ session: AgentSession) -> some View {
        Button { module.open(session) } label: {
            HStack(spacing: 8) {
                icon(session.status).frame(width: 16)
                Text(session.project).font(.system(size: 12, weight: .semibold))
                Text(Self.text(session)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(session.tool.name).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Go to its window")
        .contextMenu { Button("Disconnect \(session.tool.name)") { module.setConnected(false, session.tool) } }
    }

    static func text(_ session: AgentSession) -> String {
        switch session.status {
        case .working: session.detail.isEmpty ? "Working" : String(session.detail.prefix { !$0.isNewline })
        case .needsApproval, .asking: "Has a question for you"
        case .done: "Done"
        case .idle: "Waiting for your next message"
        }
    }

    @ViewBuilder
    private func icon(_ status: AgentSession.Status) -> some View {
        switch status {
        case .working: ProgressView().controlSize(.mini)
        case .needsApproval, .asking: Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .idle: Image(systemName: "moon.fill").foregroundStyle(.white.opacity(0.4))
        }
    }
}

/// The whole command, never shortened: it scrolls if it's long.
private struct RequestCard: View {
    let module: AgentsModule
    let session: AgentSession
    let request: AgentRequest
    /// The next request can land right where the last one was, so a double click must not approve it.
    @State private var isReady = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(session.project).fontWeight(.semibold)
                Text(request.verb).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text(session.tool.name).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
            }
            .font(.system(size: 12))
            .lineLimit(1)
            ScrollView {
                Text(request.detail).font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(7)
            }
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.09)))
            HStack(spacing: 8) {
                Button("Answer in \(session.app == nil ? "terminal" : "its window")") { module.answer(request, in: session, .askInTerminal) }
                    .buttonStyle(PillStyle())
                Spacer()
                Button("Deny") { module.answer(request, in: session, .deny) }.buttonStyle(PillStyle())
                Button("Allow") { module.answer(request, in: session, .allow) }.buttonStyle(PillStyle(tint: .accentColor))
            }
            .disabled(!isReady)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            isReady = true
        }
    }
}
