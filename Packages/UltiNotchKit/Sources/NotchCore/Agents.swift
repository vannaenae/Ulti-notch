import Foundation

/// AI coding tools that can report to the notch. Both run "hooks": small commands they start at
/// set moments, with JSON on standard input.
public enum AgentTool: String, CaseIterable, Sendable, Codable {
    case claude, codex

    public var name: String { self == .claude ? "Claude Code" : "Codex" }

    /// Where hooks live, from the home folder.
    public var settingsPath: String { self == .claude ? ".claude/settings.json" : ".codex/hooks.json" }

    /// Only long-standing event names for Claude Code: an older version could reject a settings
    /// file that names an event it doesn't know.
    var events: [String] {
        let both = ["UserPromptSubmit", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"]
        return both + (self == .claude ? ["SessionStart", "Notification"] : ["Interrupt"])
    }

    /// Seconds a request waits for an answer from the notch. Claude Code asks in the terminal at the
    /// same time, so waiting costs nothing. Codex only asks once the hook has finished.
    var answerTime: Int { self == .claude ? 600 : 60 }
}

/// One message from a hook.
public struct AgentEvent: Equatable, Sendable {
    public var tool: AgentTool
    public var session: String
    public var name: String
    /// Last part of the folder the tool works in.
    public var project: String
    /// Bundle identifier of the terminal or editor it runs in, when known.
    public var app: String?
    public var toolName: String?
    public var detail: String
    public var notification: String?

    public init(tool: AgentTool, session: String, name: String, project: String = "", app: String? = nil, toolName: String? = nil, detail: String = "", notification: String? = nil) {
        self.tool = tool
        self.session = session
        self.name = name
        self.project = project
        self.app = app
        self.toolName = toolName
        self.detail = detail
        self.notification = notification
    }

    public init?(tool: AgentTool, app: String?, json: Data) {
        guard let body = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let name = body["hook_event_name"] as? String, let session = body["session_id"] as? String else { return nil }
        self.init(tool: tool, session: session, name: name,
                  project: (body["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? "",
                  app: app?.isEmpty == false ? app : nil, toolName: body["tool_name"] as? String,
                  detail: Self.describe(body["tool_input"]), notification: body["notification_type"] as? String)
    }

    /// What the user is asked to approve, in full: nothing is left out of a command or an edit.
    static func describe(_ input: Any?) -> String {
        guard let input = input as? [String: Any], !input.isEmpty else { return input as? String ?? "" }
        if let command = input["command"] as? String { return command }
        if let command = input["command"] as? [String] { return command.joined(separator: " ") }
        if let url = input["url"] as? String { return url }
        if let file = input["file_path"] as? String {
            let new = (input["new_string"] ?? input["content"]) as? String
            return [file, new].compactMap { $0 }.joined(separator: "\n")
        }
        let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

public struct AgentRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var toolName: String
    public var detail: String
    /// Its terminal has been in front since it asked, so the user knows.
    public var isSeen = false

    public init(id: UUID, toolName: String, detail: String) {
        self.id = id
        self.toolName = toolName
        self.detail = detail
    }

    public var verb: String {
        switch toolName {
        case "Bash", "shell", "exec_command": "wants to run"
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch": "wants to change"
        case "WebFetch": "wants to open"
        default: "wants to use \(toolName)"
        }
    }
}

public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum Status: Sendable { case working, needsApproval, asking, done, idle }

    public let id: String
    public let tool: AgentTool
    public var project: String
    public var app: String?
    public var requests: [AgentRequest] = []
    public var detail = ""
    public var updatedAt: Date
    var progress = Status.idle

    public var status: Status { requests.isEmpty ? progress : .needsApproval }
}

/// Every known session, newest first. Pure: hooks go in, state comes out.
public struct AgentBoard: Equatable, Sendable {
    public private(set) var sessions: [AgentSession] = []

    public init() {}

    /// Asked as permissions, but they need a real reply, which only the terminal can take.
    private static let questions: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// `request` identifies a hook that waits for an answer. Returns the requests that no longer
    /// need one, so their hooks can be let go.
    public mutating func handle(_ event: AgentEvent, request: UUID? = nil, now: Date = Date()) -> [UUID] {
        // A tool that was killed never says goodbye.
        sessions.removeAll { now.timeIntervalSince($0.updatedAt) > 6 * 3600 }
        var session: AgentSession
        if let i = sessions.firstIndex(where: { $0.id == event.session }) {
            session = sessions.remove(at: i)
        } else {
            session = AgentSession(id: event.session, tool: event.tool, project: event.project, updatedAt: now)
        }
        session.updatedAt = now
        session.app = event.app ?? session.app
        if !event.project.isEmpty { session.project = event.project }
        var released: [UUID] = []

        func releaseAll() {
            released += session.requests.map(\.id)
            session.requests = []
        }

        switch event.name {
        case "UserPromptSubmit":
            releaseAll()
            session.progress = .working
            session.detail = ""
        case "PostToolUse":
            session.progress = .working
            session.detail = event.detail
            // Approved in the terminal: the hook isn't told, but the tool finishing says so.
            if let i = session.requests.firstIndex(where: { $0.toolName == event.toolName && $0.detail == event.detail }) {
                released.append(session.requests.remove(at: i).id)
            }
        case "PermissionRequest":
            let tool = event.toolName ?? ""
            if Self.questions.contains(tool) {
                session.progress = .asking
                if let request { released.append(request) }
            } else if let request {
                session.progress = .working
                session.requests.append(AgentRequest(id: request, toolName: tool, detail: event.detail))
            }
        case "Stop":
            releaseAll()
            session.progress = .done
        case "Interrupt":
            releaseAll()
            session.progress = .idle
        case "Notification":
            // Sent after a minute of waiting at an empty prompt. The only sign that Esc was pressed.
            if event.notification == "idle_prompt", session.status == .working { session.progress = .idle }
        case "SessionEnd":
            return session.requests.map(\.id)
        default:
            break
        }
        sessions.insert(session, at: 0)
        return released
    }

    /// Answered here, or its hook went away.
    public mutating func close(_ request: UUID) {
        for i in sessions.indices { sessions[i].requests.removeAll { $0.id == request } }
    }

    /// The user is looking at this app, so its sessions needn't call for attention.
    public mutating func markSeen(app: String) {
        for i in sessions.indices where sessions[i].app == app {
            for j in sessions[i].requests.indices { sessions[i].requests[j].isSeen = true }
        }
    }
}

public enum AgentAnswer: Sendable {
    case allow, deny
    /// Say nothing, so the tool asks in the terminal as usual.
    case askInTerminal

    /// The same reply works for Claude Code and Codex.
    public var reply: String {
        switch self {
        case .allow: #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
        case .deny: #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The user said no in UltiNotch."}}}"#
        case .askInTerminal: ""
        }
    }
}

/// Adds and removes our hooks in a tool's settings, leaving everything else as it was.
public enum AgentHooks {
    public struct NotReadable: Error {}
    private static let address = "http://ulti-notch/"

    /// Posts what the tool says to the app. Prints nothing and succeeds at once when the app isn't running.
    static func command(_ tool: AgentTool, event: String, socket: String) -> String {
        let seconds = event == "PermissionRequest" ? tool.answerTime : 3
        let path = socket.replacingOccurrences(of: "'", with: #"'\''"#)
        return "/usr/bin/curl -s -m \(seconds) --unix-socket '\(path)' -H 'Expect:' -H \"X-App: $__CFBundleIdentifier\" --data-binary @- \(address)\(tool.rawValue) 2>/dev/null || true"
    }

    /// The user's own status line sits between these, so it can be put back.
    private static let before = "{ : before-ulti-notch; ", after = "\n}"

    /// Passes on what Claude Code tells its status line, then runs the one that was there.
    static func statusLine(_ theirs: String?, socket: String) -> String {
        let path = socket.replacingOccurrences(of: "'", with: #"'\''"#)
        let send = "in=$(cat); printf '%s' \"$in\" | /usr/bin/curl -s -m 1 --unix-socket '\(path)' -H 'Expect:' --data-binary @- \(address)claude-usage >/dev/null 2>&1; "
        return send + (theirs.map { "printf '%s' \"$in\" | " + before + $0 + after } ?? "true")
    }

    private static func command(ofStatusLine line: Any?) -> String? { (line as? [String: Any])?["command"] as? String }

    public static func reportsUsage(in settings: Data?) -> Bool {
        let root = settings.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return command(ofStatusLine: root?["statusLine"])?.contains(address) == true
    }

    /// The user, or their company, switched every hook off, so nothing can arrive.
    public static func areSwitchedOff(in settings: Data?) -> Bool {
        let root = settings.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return root?["disableAllHooks"] as? Bool == true
    }

    public static func isInstalled(in settings: Data?) -> Bool {
        // Only the hooks: an edited status line may still mention us after disconnecting.
        guard let root = settings.flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: hooks, options: .withoutEscapingSlashes) else { return false }
        return String(decoding: data, as: UTF8.self).contains(address)
    }

    public static func adding(_ tool: AgentTool, to settings: Data?, socket: String) throws -> Data {
        var root = try removingOurs(settings)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for event in tool.events {
            let hook: [String: Any] = ["type": "command", "command": command(tool, event: event, socket: socket),
                                       "timeout": event == "PermissionRequest" ? tool.answerTime + 5 : 5]
            hooks[event] = (hooks[event] as? [Any] ?? []) + [["hooks": [hook]]]
        }
        root["hooks"] = hooks
        if tool == .claude {
            var line = root["statusLine"] as? [String: Any] ?? ["type": "command"]
            let theirs = line["command"] as? String
            // Anything we don't recognise stays as it is.
            if theirs.map({ !$0.contains(address) }) ?? (root["statusLine"] == nil) {
                line["command"] = statusLine(theirs, socket: socket)
                root["statusLine"] = line
            }
        }
        return try write(root)
    }

    public static func removing(from settings: Data) throws -> Data { try write(removingOurs(settings)) }

    private static func removingOurs(_ settings: Data?) throws -> [String: Any] {
        guard let settings, !settings.allSatisfy({ $0 == 10 || $0 == 13 || $0 == 32 || $0 == 9 }) else { return [:] }
        guard var root = try? JSONSerialization.jsonObject(with: settings) as? [String: Any] else { throw NotReadable() }
        if var line = root["statusLine"] as? [String: Any], let command = command(ofStatusLine: line), command.contains(address) {
            if let start = command.range(of: before), command.hasSuffix(after) {
                line["command"] = String(command[start.upperBound...].dropLast(after.count))
                root["statusLine"] = line
            } else if command.hasPrefix("in=$(cat); "), command.hasSuffix("claude-usage >/dev/null 2>&1; true") {
                root["statusLine"] = nil
            }
            // Otherwise the user has edited it, so it's theirs to keep.
        }
        guard let hooks = root["hooks"] else { return root }
        guard let events = hooks as? [String: Any] else { throw NotReadable() }
        let kept = events.compactMapValues { groups -> Any? in
            guard let groups = groups as? [[String: Any]] else { return groups }
            let others = groups.filter { group in
                !(group["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(address) == true }
            }
            return others.isEmpty && !groups.isEmpty ? nil : others
        }
        root["hooks"] = kept.isEmpty ? nil : kept
        return root
    }

    private static func write(_ root: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) + Data("\n".utf8)
    }
}

/// The few parts of an HTTP request the hooks need.
public struct HookRequest: Equatable, Sendable {
    public var path: String
    public var app: String?
    public var body: Data

    /// Nil until all of it has arrived.
    public init?(_ data: Data) {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = max(0, headers["content-length"].flatMap(Int.init) ?? 0)
        guard data.distance(from: end.upperBound, to: data.endIndex) >= length else { return nil }
        path = String(parts[1])
        app = headers["x-app"]
        body = Data(data[end.upperBound...].prefix(length))
    }
}
