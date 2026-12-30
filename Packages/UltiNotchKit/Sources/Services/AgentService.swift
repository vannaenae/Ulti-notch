import AppKit
import Network
import NotchCore

/// Hears from Claude Code and Codex through a private socket file in the user's own folder.
/// Nothing on the network, and nothing other accounts on this Mac can reach.
@MainActor
public final class AgentService: ServiceLifecycle {
    public static let key = ServiceKey<AgentService>("agents")

    public enum Message: Sendable {
        /// `request` is set when the tool waits for an answer.
        case event(AgentEvent, request: UUID?)
        case usage(ClaudeUsage)
        /// The tool stopped waiting.
        case hungUp(UUID)
    }

    /// The program itself, for the plan's limits.
    public let claude: ClaudeProgram
    /// What the tools wrote down, for names, tokens and cost.
    public let history: AgentHistory
    public let messages = Broadcast<Message>()
    /// The app the user switched to.
    public let appChanges = Broadcast<String>()
    private let socket: URL
    private let home: URL
    private var listener: NWListener?
    private var waiting: [UUID: NWConnection] = [:]
    private var appObserver: (any NSObjectProtocol)?

    public init(folder: URL = .applicationSupportDirectory.appending(path: "Ulti Notch"), home: URL = .homeDirectory) {
        socket = folder.appending(path: "agents.sock")
        self.home = home
        claude = ClaudeProgram(home: home)
        history = AgentHistory(home: home)
    }

    public func start() {
        let folder = socket.deletingLastPathComponent().path
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        listen()
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let app = Self.frontApp { self?.appChanges.send(app) } }
        }
    }

    private func listen() {
        // Left behind if the app was killed; listening fails while it exists.
        try? FileManager.default.removeItem(at: socket)
        let parameters = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        parameters.requiredLocalEndpoint = .unix(path: socket.path)
        listener = try? NWListener(using: parameters)
        listener?.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                connection.start(queue: .main)
                self?.read(connection, Data())
            }
        }
        // Without this a failure would leave the page empty until the app restarts.
        listener?.stateUpdateHandler = { [weak self] state in
            guard case .failed = state else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.listener != nil else { return }
                self.listener?.cancel()
                self.listen()
            }
        }
        listener?.start(queue: .main)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        for request in waiting.keys { answer(request, .askInTerminal) }
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        appObserver = nil
        try? FileManager.default.removeItem(at: socket)
    }

    public static var frontApp: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }

    public static func open(app: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.activate()
    }

    public func answer(_ request: UUID, _ answer: AgentAnswer) {
        guard let connection = waiting.removeValue(forKey: request) else { return }
        reply(answer.reply, to: connection)
    }

    // MARK: Requests

    private func read(_ connection: NWConnection, _ soFar: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                let all = soFar + (data ?? Data())
                if let request = HookRequest(all) {
                    self?.handle(request, connection)
                } else if isComplete || error != nil || all.count > 32_000_000 {
                    connection.cancel()
                } else {
                    self?.read(connection, all)
                }
            }
        }
    }

    private func handle(_ request: HookRequest, _ connection: NWConnection) {
        if request.path == "/claude-usage" {
            reply("", to: connection)
            if let usage = ClaudeUsage(statusLine: request.body) { messages.send(.usage(usage)) }
            Task { [history] in await history.hear(statusLine: request.body) }
            return
        }
        guard let tool = AgentTool(rawValue: String(request.path.dropFirst())),
              let event = AgentEvent(tool: tool, app: request.app, json: request.body) else { return reply("", to: connection) }
        guard event.name == "PermissionRequest" else {
            reply("", to: connection)
            return messages.send(.event(event, request: nil))
        }
        let id = UUID()
        waiting[id] = connection
        messages.send(.event(event, request: id))
        // Nothing more is coming, so this only returns when the other side hangs up.
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, self.waiting.removeValue(forKey: id) != nil else { return }
                connection.cancel()
                self.messages.send(.hungUp(id))
            }
        }
    }

    private func reply(_ body: String, to connection: NWConnection) {
        let text = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: Connecting a tool

    /// The settings file behind any link, so a linked dotfiles setup stays linked.
    private func settings(_ tool: AgentTool) -> URL { home.appending(path: tool.settingsPath).resolvingSymlinksInPath() }

    public func isInstalled(_ tool: AgentTool) -> Bool {
        FileManager.default.fileExists(atPath: home.appending(path: tool.settingsPath).deletingLastPathComponent().path)
            || (tool == .claude && claude.isInstalled)
    }

    public func isConnected(_ tool: AgentTool) -> Bool { AgentHooks.isInstalled(in: try? Data(contentsOf: settings(tool))) }

    public func isSwitchedOff(_ tool: AgentTool) -> Bool { AgentHooks.areSwitchedOff(in: try? Data(contentsOf: settings(tool))) }

    /// Connections made before UltiNotch showed each step lack the hooks for it.
    public func reportsSteps(_ tool: AgentTool) -> Bool { AgentHooks.reportsSteps(in: try? Data(contentsOf: settings(tool))) }

    public func setConnected(_ on: Bool, _ tool: AgentTool, tellsFailures: Bool = false) throws {
        let file = settings(tool)
        let old = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        if on {
            let new = try AgentHooks.adding(tool, to: old, socket: socket.path, tellsFailures: tellsFailures)
            // The file as it was before the first time, in case anyone wants it back.
            let backup = file.appendingPathExtension("before-ulti-notch")
            // Copied, so a private file stays private: it can hold API keys.
            if let old, !AgentHooks.isInstalled(in: old), !FileManager.default.fileExists(atPath: backup.path) {
                try FileManager.default.copyItem(at: file, to: backup)
            }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try new.write(to: file, options: .atomic)
        } else if let old {
            try AgentHooks.removing(from: old).write(to: file, options: .atomic)
        }
    }
}
