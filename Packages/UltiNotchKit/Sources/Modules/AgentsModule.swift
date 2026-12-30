import AppKit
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
        summary: "Shows when Claude Code or Codex is working, done, or waiting for you, with each conversation's name, tokens and cost.",
        symbolName: "terminal.fill",
        services: [AgentService.key.name]
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { AgentsModule() }
    }

    var board = AgentBoard()
    /// Tools on this Mac, and whether they report here.
    var tools: [AgentTool: Bool] = [:]
    var notice: String?
    /// Connected before the notch showed each step, so it hears less than it could.
    var needsUpdate: [AgentTool] = []
    /// When Claude Code was last asked and didn't answer. Nil once it has.
    var failedAt: Date?
    /// One has finished what it was asked.
    @ObservationIgnored public var onDone: (@MainActor () -> Void)?
    /// Kept between launches: Claude Code only reports while it's in use.
    var usage: ClaudeUsage?
    /// From Codex's own history, so as old as its last answer on this Mac.
    var codexUsage: ClaudeUsage?
    /// Claude Code's last answer about the plan, nil until asked.
    var plan: ClaudePlan?
    /// Today's, on this Mac.
    var tokens: AgentTokens?
    /// Recent ones, newest first.
    var conversations: [AgentConversation] = []
    /// By conversation, from what the tools wrote down.
    var names: [String: String] = [:]
    var hasCopiedSignIn = false
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var reportedAt = Date.distantPast
    @ObservationIgnored private var savedAt = Date.distantPast
    /// How many screens show the page right now.
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var warnings = LimitWarnings()
    /// When the last "is done" or "has a question" goes away.
    @ObservationIgnored private var newsEnds = Date.distantPast
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: AgentService?
    @ObservationIgnored private var subscriptions: (Int, Int)?
    private static let usageKey = "agents.claudeUsage"
    static let namesKey = "agents.names"
    static let limitsKey = "agents.limits"
    static let tokensKey = "agents.tokens"
    static let announceKey = "agents.announce"
    /// Whether progress takes music's place beside the camera.
    static let overMusic = NumberSetting("agents.overMusic", 0)
    private static let warningsKey = "agents.limitWarnings"
    /// How much of a plan is used before saying so, in percent. 0 is never.
    static let warnAt = NumberSetting("agents.warnAt", 80)
    /// How far back the list of conversations goes.
    static let days = NumberSetting("agents.days", 7)
    private static func isOn(_ key: String) -> Bool { NumberSetting(key, 1).value != 0 }
    @ObservationIgnored private var settings: SettingsObserver?
    @ObservationIgnored private var usedOverMusic = 0

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(AgentService.key) else { return }
        self.service = service
        usage = UserDefaults.standard.data(forKey: Self.usageKey).flatMap { try? JSONDecoder().decode(ClaudeUsage.self, from: $0) }
        warnings = UserDefaults.standard.data(forKey: Self.warningsKey).flatMap { try? JSONDecoder().decode(LimitWarnings.self, from: $0) } ?? LimitWarnings()
        subscriptions = (service.messages.subscribe { [weak self] in self?.hear($0) },
                         service.appChanges.subscribe { [weak self] in self?.switched(to: $0) })
        usedOverMusic = Self.overMusic.value
        settings = SettingsObserver { [weak self] in
            guard let self, usedOverMusic != Self.overMusic.value else { return }
            usedOverMusic = Self.overMusic.value
            publish()
        }
        refreshTools()
    }

    public func deactivate() async {
        settings = nil
        if let subscriptions {
            service?.messages.unsubscribe(subscriptions.0)
            service?.appChanges.unsubscribe(subscriptions.1)
        }
        subscriptions = nil
        plan = nil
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

    /// The first one the user doesn't know about yet.
    private var unseen: (session: AgentSession, request: AgentRequest)? {
        for session in board.sessions { if let first = session.requests.first(where: { !$0.isSeen }) { return (session, first) } }
        return nil
    }

    /// The conversation's own name when it has one, or the folder it works in.
    func title(_ session: AgentSession) -> String {
        (Self.isOn(Self.namesKey) ? names[session.id] : nil) ?? session.project
    }

    // MARK: Usage

    func refreshHistory() async {
        guard let service else { return }
        let connected = AgentTool.allCases.filter { tools[$0] == true }
        guard !connected.isEmpty else { return forgetHistory() }
        let today = Calendar.current.startOfDay(for: Date())
        let start = Calendar.current.date(byAdding: .day, value: 1 - Self.days.value, to: today) ?? today
        let report = await service.history.report(on: connected, today: today, since: start)
        // Disconnected in the meantime.
        guard AgentTool.allCases.contains(where: { tools[$0] == true }) else { return forgetHistory() }
        tokens = report.today
        conversations = report.conversations
        names = report.names
        codexUsage = report.codexLimits
        warnAboutLimits()
    }

    private func forgetHistory() {
        tokens = nil
        conversations = []
        names = [:]
        codexUsage = nil
    }

    /// While the page is open. Otherwise Claude Code is only asked now and then, when a conversation is done.
    func watchUsage() async {
        viewers += 1
        defer { viewers -= 1 }
        while !Task.isCancelled {
            // The files on this Mac each minute. Claude Code itself less often: see `refreshUsage`.
            await refreshUsage()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func refreshUsage() async {
        await refreshHistory()
        // Opening and closing the notch shouldn't start it each time. Two minutes is under 1% of the
        // shortest limit. After no answer it waits longer, so a problem there isn't made worse from here.
        if Self.isOn(Self.limitsKey) { askClaude(ifNotAskedFor: failedAt == nil ? Self.askEvery : Self.askAgainAfterFailure) }
    }

    static let askEvery: TimeInterval = 115, askAgainAfterFailure: TimeInterval = 290

    /// Never twice at once.
    private func askClaude(ifNotAskedFor seconds: TimeInterval) {
        guard tools[.claude] == true, let service, asking == nil, Date().timeIntervalSince(askedAt) > seconds else { return }
        askedAt = Date()
        // Its own task, so an answer still counts when the page has closed meanwhile.
        asking = Task { [weak self] in
            let answer = await service.claude.plan()
            guard let self else { return }
            asking = nil
            plan = answer
            failedAt = answer == .noAnswer || answer == .noProgram ? Date() : nil
            switch answer {
            // Straight from the source, so it replaces what was there, even with a lower number.
            case .limits(let new): save(new)
            // Unless a session in the terminal, which can be signed in differently, just reported some.
            case .noLimits where Date().timeIntervalSince(reportedAt) > 600: save(nil)
            case .noLimits, .noAnswer, .noProgram: break
            }
        }
    }

    /// The user signs in to Claude Code themselves, in Terminal.
    func openTerminalToSignIn() {
        guard let command = service?.claude.signInCommand else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        hasCopiedSignIn = true
        askedAt = .distantPast
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    }

    private func save(_ new: ClaudeUsage?) {
        // A busy session repeats the same numbers all day, and each write wakes everything that follows the settings.
        let isNews = usage?.session != new?.session || usage?.week != new?.week || Date().timeIntervalSince(savedAt) > 60
        usage = new
        guard isNews else { return }
        savedAt = Date()
        UserDefaults.standard.set(new.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.usageKey)
        warnAboutLimits()
    }

    /// Says once that a plan is nearly used. Runs when there are new numbers, never by itself.
    private func warnAboutLimits() {
        // Later, once a question is answered: it matters more, and its card covers the numbers on the page.
        guard context != nil, unseen == nil, viewers == 0 || (!needsAnswer && Self.isOn(Self.limitsKey)) else { return }
        let wait = newsEnds.timeIntervalSinceNow
        guard wait <= 0 else {
            // It would take the place of "is done", which often comes at the same moment.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                self?.warnAboutLimits()
            }
            return
        }
        var plans: [AgentTool: ClaudeUsage] = [:]
        if tools[.claude] == true { plans[.claude] = usage }
        if tools[.codex] == true { plans[.codex] = codexUsage }
        let before = warnings
        let warning = warnings.check(plans, level: Self.warnAt.value)
        if warnings != before { UserDefaults.standard.set(try? JSONEncoder().encode(warnings), forKey: Self.warningsKey) }
        // Someone looking at the page sees the numbers, so that counts as said.
        guard let warning, viewers == 0 else { return }
        // Longer than "is done", so it comes back after one that arrives right behind it.
        context?.publish(key: "limit", content: Self.limit(warning), priority: .high, lifetime: .transient(seconds: 10), requestsPeek: true)
    }

    static func limit(_ warning: LimitWarning) -> ActivityContent {
        let text = warning.text()
        return ActivityContent(leading: .symbol("terminal.fill"), trailing: .text("\(warning.shownPercent)%", tint: warning.isUsedUp ? .critical : .warning),
                               accessibilityLabel: text, headline: text)
    }

    // MARK: Hearing

    private func hear(_ message: AgentService.Message) {
        switch message {
        case .usage(let new):
            reportedAt = Date()
            save(usage?.merged(with: new) ?? new)
            return
        case .hungUp(let request):
            board.close(request)
        case .event(let event, let request):
            for id in board.handle(event, request: request) { service?.answer(id, .askInTerminal) }
            let front = AgentService.frontApp
            if let front { board.markSeen(app: front) }
            if let session = board.sessions.first(where: { $0.id == event.session }), front == nil || session.app != front {
                // A new conversation gets its name while it works, so look before saying it.
                Task { [weak self] in
                    guard event.name == "Stop" else { self?.announce(event, session); return }
                    await self?.refreshHistory()
                    // By now they may have come back to it, or asked for more.
                    let front = AgentService.frontApp
                    guard let self, let now = board.sessions.first(where: { $0.id == event.session }), now.status == .done, front == nil || now.app != front else { return }
                    announce(event, now)
                }
            } else if event.name == "Stop", event.tool == .codex {
                // Its limits moved, even if they're looking right at it.
                Task { [weak self] in await self?.refreshHistory() }
            }
            // Only the terminal has a status line that reports by itself. Elsewhere, ask now and then.
            if event.name == "Stop", event.tool == .claude, Self.warnAt.value > 0, Date().timeIntervalSince(reportedAt) > 600 {
                askClaude(ifNotAskedFor: 600)
            }
            if event.name == "UserPromptSubmit" { Task { [weak self] in await self?.refreshHistory() } }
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
        let isEnd = event.name == "Stop" || event.name == "StopFailure"
        guard isEnd ? Self.isOn(Self.announceKey) : event.name == "PermissionRequest" && session.status == .asking else { return }
        let hasFailed = event.name == "StopFailure"
        let text = "\(Self.short(title(session))) \(hasFailed ? session.words.prefix(1).lowercased() + session.words.dropFirst() : isEnd ? "is done" : "has a question")"
        let icon = hasFailed ? Glyph.symbol("xmark", tint: .critical) : isEnd ? .symbol("checkmark", tint: .positive) : .symbol("questionmark", tint: .warning)
        if isEnd, !hasFailed { onDone?() }
        newsIsQuestion = !isEnd
        newsEnds = Date().addingTimeInterval(5)
        context?.publish(key: "news", content: ActivityContent(leading: .symbol("terminal.fill"), trailing: icon, accessibilityLabel: text, headline: text),
                         priority: isEnd ? .high : .critical, lifetime: .transient(seconds: 5), requestsPeek: true)
    }

    @ObservationIgnored private var newsIsQuestion = false
    public var isConnected: Bool { tools.values.contains(true) }

    /// A tool has a question or needs a yes.
    public var isWaitedFor: Bool { board.sessions.contains(where: \.isWaiting) }

    private func publish() {
        // Answered: "has a question" isn't true any more, also if it was still waiting its turn.
        if newsIsQuestion, !isWaitedFor {
            newsIsQuestion = false
            context?.withdraw(key: "news")
        }
        if let (session, request) = unseen {
            context?.publish(key: "ask", content: Self.asking(title(session), request), priority: .critical, requestsPeek: true)
        } else {
            context?.withdraw(key: "ask")
            // One may have waited for the answer.
            warnAboutLimits()
        }
        if let session = board.foremost {
            // Low, so music keeps its place, unless it waits for the user or they'd rather see this. Ends by itself if a tool was killed mid-task.
            let others = board.sessions.count { $0.isWaiting || $0.status == .working } - 1
            context?.publish(key: "work", content: Self.progress(session, others: others),
                             priority: session.isWaiting || Self.overMusic.value != 0 ? .normal : .low, lifetime: .transient(seconds: 1800))
        } else {
            context?.withdraw(key: "work")
        }
    }

    /// Who, what it's doing and for how long. One that waits for the user is orange with a hand, so it's never taken for one at work.
    static func progress(_ session: AgentSession, others: Int) -> ActivityContent {
        let name = session.tool.shortName + (others > 0 ? " +\(others)" : "")
        let more = others > 0 ? ". \(others) more" : ""
        if session.isWaiting {
            return ActivityContent(leading: .caption(name, session.words, tint: .warning), trailing: .symbol("hand.raised.fill", tint: .warning),
                                   accessibilityLabel: "\(session.tool.name) is waiting for you\(more)")
        }
        return ActivityContent(leading: .caption(name, session.words), trailing: session.startedAt.map { .elapsed(since: $0) } ?? .symbol("ellipsis", tint: .secondary),
                               accessibilityLabel: "\(session.tool.name): \(session.words)\(more)")
    }

    /// There's one line under the notch, and what happened matters more than the rest of a long name.
    static func short(_ title: String) -> String { title.count > 18 ? title.prefix(17).trimmingCharacters(in: .whitespaces) + "…" : title }

    static func asking(_ title: String, _ request: AgentRequest) -> ActivityContent {
        let text = "\(short(title)) \(request.verb) \(request.detail.prefix { !$0.isNewline })"
        return ActivityContent(leading: .symbol("terminal.fill", tint: .warning), trailing: .symbol(request.questions == nil ? "hand.raised.fill" : "questionmark", tint: .warning),
                               accessibilityLabel: text, headline: text)
    }

    // MARK: Doing

    func answer(_ request: AgentRequest, in session: AgentSession, _ answer: AgentAnswer) {
        service?.answer(request.id, answer)
        if case .deny = answer { board.refuse(request.id) } else { board.close(request.id) }
        publish()
        if case .askInTerminal = answer { open(session) }
    }

    func open(_ session: AgentSession) {
        if let app = session.app { AgentService.open(app: app) }
    }

    func refreshTools() {
        guard let service else { return }
        board.removeOld()
        tools = AgentTool.allCases.filter(service.isInstalled).reduce(into: [:]) { $0[$1] = service.isConnected($1) }
        needsUpdate = AgentTool.allCases.filter { tools[$0] == true && !service.reportsSteps($0) }
        if let off = AgentTool.allCases.first(where: { tools[$0] == true && service.isSwitchedOff($0) }) {
            notice = "Hooks are off in ~/\(off.settingsPath) (disableAllHooks)"
        } else if notice?.hasPrefix("Hooks are off") == true {
            notice = nil
        }
    }

    func setConnected(_ on: Bool, _ tool: AgentTool) {
        guard let service else { return }
        guard on, tool == .claude else { return connect(on, tool, tellsFailures: false) }
        Task { connect(on, tool, tellsFailures: await service.claude.tellsFailures()) }
    }

    private func connect(_ on: Bool, _ tool: AgentTool, tellsFailures: Bool) {
        do {
            try service?.setConnected(on, tool, tellsFailures: tellsFailures)
            notice = !on ? nil : tool == .codex ? "In Codex, type /hooks and trust the new hooks." : "Connected. Sessions show up after your next message in Claude Code."
        } catch {
            notice = "Couldn't read ~/\(tool.settingsPath), so nothing was changed."
        }
        refreshTools()
        Task { await refreshUsage() }
    }
}

struct AgentsView: View {
    let module: AgentsModule
    @State var showsConversations = false
    @AppStorage(AgentsModule.limitsKey) private var showsLimits = true
    @AppStorage(AgentsModule.tokensKey) private var showsTokens = true

    var body: some View {
        Group {
            if let (session, request) = module.currentRequest {
                if let questions = request.questions {
                    QuestionCard(module: module, session: session, request: request, questions: questions).id(request.id)
                } else {
                    RequestCard(module: module, session: session, request: request).id(request.id)
                }
            } else if showsConversations {
                ConversationList(conversations: module.conversations) { showsConversations = false }
            } else {
                let codex = showsLimits ? module.codexUsage?.current() : nil
                // Both plans and the tokens leave room for one more line. Settings has the buttons too.
                let isFull = codex != nil && module.tools[.claude] != false && showsTokens && module.tokens != nil
                let update = isFull ? nil : module.needsUpdate.first
                VStack(spacing: 5) {
                    if showsLimits, module.tools[.claude] != false { ClaudeRow(module: module, isNamed: codex != nil) }
                    if let codex { UsageRow(usage: codex, tool: .codex, isNamed: true) }
                    if showsTokens, let tokens = module.tokens { TokensRow(tokens: tokens) { showsConversations = true } }
                    if let update { UpdateRow(module: module, tool: update) }
                    if module.board.sessions.isEmpty {
                        connect(hasButtons: !isFull && update == nil)
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 2) {
                                ForEach(module.board.sessions) { session in
                                    row(session)
                                    if session.id == module.board.sessions.first?.id { StepsList(session: session) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .task {
            module.refreshTools()
            await module.watchUsage()
        }
    }

    private func connect(hasButtons: Bool) -> some View {
        VStack(spacing: 9) {
            Text(module.notice ?? (module.tools.isEmpty ? "Install Claude Code or Codex, then connect it here" : module.tools.values.contains(true) ? "Nothing running right now" : "See your coding sessions here, and approve without switching windows"))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            if hasButtons {
                HStack(spacing: 8) {
                    ForEach(AgentTool.allCases.filter { module.tools[$0] != nil }, id: \.self) { tool in
                        let isOn = module.tools[tool] == true
                        Button(isOn ? "Disconnect \(tool.name)" : "Connect \(tool.name)") { module.setConnected(!isOn, tool) }
                            .buttonStyle(PillStyle(tint: isOn ? .white.opacity(0.14) : .islandAccent))
                            .help(isOn ? "Takes UltiNotch out of ~/\(tool.settingsPath)" : "Adds UltiNotch to ~/\(tool.settingsPath) and keeps a copy of the old file")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ session: AgentSession) -> some View {
        Button { module.open(session) } label: {
            HStack(spacing: 8) {
                icon(session.status).frame(width: 16)
                Text(module.title(session)).font(.system(size: 12, weight: .semibold))
                Text(session.words).font(.system(size: 11)).foregroundStyle(session.isWaiting ? .orange : .white.opacity(0.6)).truncationMode(.middle)
                Spacer(minLength: 4)
                Elapsed(session: session)
                Text(session.tool.name).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).fixedSize()
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Go to its window. It's working in \(session.project).")
        .contextMenu { Button("Disconnect \(session.tool.name)") { module.setConnected(false, session.tool) } }
    }

    @ViewBuilder
    private func icon(_ status: AgentSession.Status) -> some View {
        switch status {
        case .working: ProgressView().controlSize(.mini)
        case .needsApproval, .asking: Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .idle: Image(systemName: "moon.fill").foregroundStyle(.white.opacity(0.4))
        }
    }
}

/// How long it has worked on the last message, or how long that took. Nothing when nobody saw it start.
private struct Elapsed: View {
    let session: AgentSession

    var body: some View {
        if let start = session.startedAt {
            Group {
                if let end = session.endedAt {
                    Text(Duration.seconds(max(0, end.timeIntervalSince(start))).formatted(.time(pattern: .minuteSecond)))
                } else {
                    Text(timerInterval: start...start.addingTimeInterval(86_400), countsDown: false).multilineTextAlignment(.trailing).frame(width: 46, alignment: .trailing)
                }
            }
            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.6)).fixedSize()
        }
    }
}

/// The last few things it did, newest first.
private struct StepsList: View {
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(session.steps.suffix(4).reversed().enumerated()), id: \.offset) { _, step in
                HStack(spacing: 6) {
                    Image(systemName: step.hasFailed ? "xmark" : step.endedAt == nil ? "arrow.right" : "checkmark")
                        .font(.system(size: 8, weight: .bold)).frame(width: 10)
                        .foregroundStyle(step.hasFailed ? .red : .white.opacity(step.endedAt == nil ? 0.9 : 0.4))
                    Text(step.words).foregroundStyle(.white.opacity(step.endedAt == nil ? 0.9 : 0.55))
                    if !step.detail.isEmpty, !step.detail.hasPrefix("{") {
                        Text(step.detail).foregroundStyle(.white.opacity(0.35)).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 10))
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 8)
    }
}

/// Changing the tool's settings file again is the user's call, so it's a button and not something done quietly.
private struct UpdateRow: View {
    let module: AgentsModule
    let tool: AgentTool

    var body: some View {
        HStack(spacing: 8) {
            Text("\(tool.name) can show each step here").lineLimit(1)
            Spacer(minLength: 4)
            Button("Update Connection") { module.setConnected(true, tool) }.buttonStyle(PillStyle(tint: .islandAccent))
                .help("Adds the new hooks to ~/\(tool.settingsPath). Nothing else in that file changes.")
        }
        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
    }
}

/// The plan's limits, or what's in the way of showing them.
private struct ClaudeRow: View {
    let module: AgentsModule
    let isNamed: Bool

    var body: some View {
        if let usage = module.usage?.current() {
            UsageRow(usage: usage, tool: .claude, isNamed: isNamed, hasFailed: module.failedAt != nil)
        } else if module.plan == .noLimits {
            HStack(spacing: 8) {
                Text(module.hasCopiedSignIn ? "Paste it in Terminal and press Return" : "Sign in to Claude Code to see your plan's limits")
                Spacer(minLength: 4)
                Button(module.hasCopiedSignIn ? "Copy Again" : "Copy Command") { module.openTerminalToSignIn() }
                    .buttonStyle(PillStyle(tint: .islandAccent))
                    .help("Copies Claude Code's own sign-in command and opens Terminal. UltiNotch never sees your login.")
            }
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
        } else if let problem {
            Text(problem).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
    }

    private var problem: String? {
        switch module.plan {
        case nil: module.tools[.claude] == true ? "Asking Claude Code about your plan…" : nil
        case .noAnswer: "Claude Code didn't say how much is used. Updating it may help."
        case .noProgram: "Couldn't find Claude Code to ask about your plan"
        case .limits, .noLimits: nil
        }
    }
}

/// Today's tokens, leading to the list by conversation.
private struct TokensRow: View {
    let tokens: AgentTokens
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text("Tokens today").foregroundStyle(.white.opacity(0.6))
                Text("\(tokens.input.short) in").fontWeight(.semibold)
                Text("\(tokens.output.short) out").fontWeight(.semibold)
                Spacer(minLength: 2)
                Text("By conversation").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.55))
            }
            .font(.system(size: 11)).monospacedDigit().lineLimit(1)
            .frame(height: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("agents.tokens")
        .help("On this Mac. \(tokens.cached.short) of what went in was read again from the cache. Chats in the browser and cloud sessions aren't counted.")
    }
}

/// What each conversation used, with its cost.
struct ConversationList: View {
    let conversations: [AgentConversation]
    let back: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                IslandButton("chevron.left", label: "Back", size: 12, action: back)
                Text(AgentsModule.days.value == 1 ? "Used today" : "Used in the last \(AgentsModule.days.value) days").fontWeight(.semibold)
                Text("each counted from its start").foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                Spacer(minLength: 4)
                let cost = conversations.compactMap(\.cost).reduce(0, +)
                if cost > 0 { Text("≈ \(cost.dollars)").fontWeight(.semibold).help("All of these, where the cost is known. \(Self.costHelp)") }
            }
            .font(.system(size: 11)).monospacedDigit()
            .frame(height: 20)
            if conversations.isEmpty {
                Text("Nothing yet. Conversations on this Mac show up here.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).frame(maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 2) { ForEach(conversations) { row($0) } }
                }
            }
        }
    }

    private static let costHelp = "What the tokens would cost at API prices. A subscription doesn't charge you this."

    private func row(_ conversation: AgentConversation) -> some View {
        HStack(spacing: 6) {
            Text(title(conversation)).font(.system(size: 12, weight: .semibold)).truncationMode(.middle)
            Text(conversation.tool.name).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
            Spacer(minLength: 4)
            Group {
                Text("\(conversation.tokens.input.short) in  \(conversation.tokens.output.short) out").foregroundStyle(.white.opacity(0.6))
                Text(conversation.cost.map { "≈ \($0.dollars)" } ?? "–").fontWeight(.semibold).frame(minWidth: 50, alignment: .trailing)
            }
            .font(.system(size: 11)).monospacedDigit().fixedSize()
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))
        .help("\(conversation.project). " + (conversation.cost != nil ? Self.costHelp : conversation.tool == .claude ? "Claude Code hasn't said what this cost." : "UltiNotch doesn't know what its model costs."))
        .accessibilityElement(children: .combine)
    }

    private func title(_ conversation: AgentConversation) -> String {
        let name = NumberSetting(AgentsModule.namesKey, 1).value != 0 ? conversation.name : nil
        return name ?? (conversation.project.isEmpty ? "Untitled" : conversation.project)
    }
}

private extension Int {
    var short: String { formatted(.number.notation(.compactName).precision(.significantDigits(1...3))) }
}

private extension Double {
    var dollars: String { formatted(.currency(code: "USD").presentation(.narrow)) }
}

/// The two limits of a plan, side by side.
struct UsageRow: View {
    let usage: ClaudeUsage
    let tool: AgentTool
    /// Says whose they are, which only matters with two rows.
    let isNamed: Bool
    /// The last time it was asked, no answer came.
    var hasFailed = false

    private var plan: String { tool.shortName }

    var body: some View {
        // Once a minute, and only while it's on screen: the countdowns, and whether the numbers are still new.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let isStale = hasFailed || usage.isStale(at: context.date)
            VStack(spacing: 2) {
                HStack(spacing: 14) {
                    if isNamed { Text(plan).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).frame(width: 38, alignment: .leading) }
                    if let session = usage.session { meter(session.name ?? "5 hours", session, context.date) }
                    if let week = usage.week { meter(week.name ?? "Week", week, context.date) }
                }
                .opacity(isStale ? 0.55 : 1)
                if isStale {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.badge.exclamationmark").font(.system(size: 9))
                        Text("\(hasFailed ? "Couldn't refresh. " : "")Old numbers, from \(reported)")
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
            }
        }
        .help("Your \(plan) plan, as \(tool.name) last reported it: \(reported)")
    }

    /// With the day when that wasn't today.
    private var reported: String {
        let time = usage.updatedAt.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(usage.updatedAt) ? time : "\(usage.updatedAt.formatted(.dateTime.weekday(.wide))) \(time)"
    }

    private func meter(_ name: String, _ window: ClaudeUsage.Window, _ now: Date) -> some View {
        let level = ClaudeUsage.level(window.percent, near: AgentsModule.warnAt.value)
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(name).foregroundStyle(.white.opacity(0.6))
                // A different sign for each, not only another colour.
                if level != .calm {
                    Image(systemName: level == .reached ? "nosign" : "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(Self.tint(level))
                }
                Text(level == .reached ? "Limit reached" : "\(min(99, Int(window.percent.rounded())))%").fontWeight(.semibold).monospacedDigit()
                Spacer(minLength: 2)
                if let reset = window.resetsAt {
                    Text("resets in \(ClaudeUsage.countdown(to: reset, now: now))").font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.55))
                        .help("At \(Self.reset(reset))")
                }
            }
            .font(.system(size: 11))
            .lineLimit(1)
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.14))
                Capsule().fill(Self.tint(level)).frame(width: max(4, geo.size.width * window.percent / 100))
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .combine)
    }

    static func tint(_ level: ClaudeUsage.Level) -> Color { level == .reached ? .red : level == .near ? .orange : .islandAccent }

    static func reset(_ date: Date, now: Date = Date()) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return date.timeIntervalSince(now) < 24 * 3600 ? time : "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)"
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
                Text(module.title(session)).fontWeight(.semibold)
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
                Button("Allow") { module.answer(request, in: session, .allow) }.buttonStyle(PillStyle(tint: .islandAccent))
                    .accessibilityIdentifier("agents.allow")
            }
            .disabled(!isReady)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            isReady = true
        }
    }
}

/// Claude Code's questions, one at a time. One with a single answer is sent by a click.
private struct QuestionCard: View {
    let module: AgentsModule
    let session: AgentSession
    let request: AgentRequest
    let questions: AgentQuestions
    @State private var index = 0
    /// The places of the choices picked, question by question.
    @State private var chosen: [Int: Set<Int>] = [:]
    /// The next question can land right where the last one was, so a double click must not answer it.
    @State private var isReady = false

    private var question: AgentQuestions.Question { questions.list[index] }
    private var isLast: Bool { index == questions.list.count - 1 }
    private var sendsAtOnce: Bool { questions.list.count == 1 && !question.allowsSeveral }
    private var picked: Set<Int> { chosen[index] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if index > 0 { IslandButton("chevron.left", label: "Previous question", size: 12) { show(index - 1) } }
                Text(module.title(session)).font(.system(size: 12, weight: .semibold))
                Text(hint).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).layoutPriority(1)
                Spacer(minLength: 4)
                Button("Answer in \(session.app == nil ? "terminal" : "its window")") { module.answer(request, in: session, .askInTerminal) }
                    .buttonStyle(PillStyle())
                    .fixedSize()
                    .help("To type your own answer")
                if !sendsAtOnce {
                    Button(isLast ? "Send" : "Next") { if isLast { send() } else { show(index + 1) } }
                        .buttonStyle(PillStyle(tint: .islandAccent))
                        .fixedSize()
                        .opacity(picked.isEmpty ? 0.4 : 1)
                        .disabled(picked.isEmpty)
                        .accessibilityIdentifier("agents.next")
                }
            }
            .lineLimit(1)
            .frame(height: 23)
            // Nothing is shortened: a long one scrolls.
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(question.text).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5, alignment: .top), GridItem(.flexible(), alignment: .top)], alignment: .leading, spacing: 5) {
                        ForEach(Array(question.choices.enumerated()), id: \.offset) { choice($0.offset, $0.element) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Its own view for each question, so the next one starts at the top.
            .id(index)
        }
        .disabled(!isReady)
        .task(id: index) {
            try? await Task.sleep(for: .milliseconds(600))
            isReady = true
        }
    }

    private var hint: String {
        let place = questions.list.count > 1 ? "\(index + 1) of \(questions.list.count):" : "asks,"
        return "\(place) pick \(question.allowsSeveral ? "any" : "one") of \(question.choices.count)"
    }

    private func choice(_ i: Int, _ choice: AgentQuestions.Choice) -> some View {
        let isOn = picked.contains(i)
        return Button { pick(i) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if !sendsAtOnce {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 11))
                        .foregroundStyle(isOn ? Color.islandAccent : .white.opacity(0.4))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.label).font(.system(size: 11, weight: .semibold))
                    if !choice.detail.isEmpty { Text(choice.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(isOn ? 0.2 : 0.09)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(choice.detail.isEmpty ? choice.label : "\(choice.label). \(choice.detail)")
        .accessibilityIdentifier("agents.choice.\(i)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func pick(_ i: Int) {
        var new: Set<Int> = question.allowsSeveral ? picked : []
        if picked.contains(i) { new.remove(i) } else { new.insert(i) }
        chosen[index] = new
        if sendsAtOnce { send() }
    }

    private func show(_ new: Int) {
        isReady = false
        index = new
    }

    private func send() {
        module.answer(request, in: session, .choices(questions, questions.list.indices.map { chosen[$0] ?? [] }))
    }
}
