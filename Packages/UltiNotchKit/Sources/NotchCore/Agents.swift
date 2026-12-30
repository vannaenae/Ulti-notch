import Foundation

/// AI coding tools that can report to the notch. Both run "hooks": small commands they start at
/// set moments, with JSON on standard input.
public enum AgentTool: String, CaseIterable, Sendable, Codable {
    case claude, codex

    public var name: String { self == .claude ? "Claude Code" : "Codex" }
    /// For beside the camera, where there's room for one word.
    public var shortName: String { self == .claude ? "Claude" : "Codex" }

    /// Where hooks live, from the home folder.
    public var settingsPath: String { self == .claude ? ".claude/settings.json" : ".codex/hooks.json" }

    /// Only long-standing event names for Claude Code: an older version could reject a settings
    /// file that names an event it doesn't know. The ones about failures are newer, so they need a
    /// version that has them. Codex has none, so a failed turn there can't be told from a finished one.
    func events(tellsFailures: Bool) -> [String] {
        let both = ["UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"]
        guard self == .claude else { return both + ["Interrupt"] }
        return both + ["SessionStart", "Notification"] + (tellsFailures ? Self.failures : [])
    }

    static let failures = ["PostToolUseFailure", "StopFailure"]

    /// Whether `claude --version` is one that reports failures: https://code.claude.com/docs/en/changelog, 2.1.78.
    public static func tellsFailures(version: String) -> Bool {
        let parts = version.prefix { $0.isNumber || $0 == "." }.split(separator: ".").compactMap { Int($0) }
        return parts.count == 3 && !parts.lexicographicallyPrecedes([2, 1, 78])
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
    public var questions: AgentQuestions?
    /// The same before and after one use of a tool.
    public var toolUse: String?
    /// The user pressed Esc while a tool ran.
    public var isInterrupt = false
    /// Why a turn failed, in the tool's own code word.
    public var error: String?

    public init(tool: AgentTool, session: String, name: String, project: String = "", app: String? = nil, toolName: String? = nil, detail: String = "", notification: String? = nil,
                questions: AgentQuestions? = nil) {
        self.tool = tool
        self.session = session
        self.name = name
        self.project = project
        self.app = app
        self.toolName = toolName
        self.detail = detail
        self.notification = notification
        self.questions = questions
    }

    public init?(tool: AgentTool, app: String?, json: Data) {
        guard let body = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let name = body["hook_event_name"] as? String, let session = body["session_id"] as? String else { return nil }
        let questions = tool == .claude && body["tool_name"] as? String == "AskUserQuestion" ? AgentQuestions(body["tool_input"]) : nil
        self.init(tool: tool, session: session, name: name,
                  project: (body["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? "",
                  app: app?.isEmpty == false ? app : nil, toolName: body["tool_name"] as? String,
                  // The same before and after answering, which is how the board knows it's done.
                  detail: questions?.list.map(\.text).joined(separator: "\n") ?? Self.describe(body["tool_input"]),
                  notification: body["notification_type"] as? String, questions: questions)
        toolUse = body["tool_use_id"] as? String
        isInterrupt = body["is_interrupt"] as? Bool ?? false
        error = body["error"] as? String
    }

    /// What the user is asked to approve. The short form is only for input that has nothing else
    /// worth knowing in it. With anything more, all of it is shown.
    static func describe(_ input: Any?) -> String {
        guard let input = input as? [String: Any], !input.isEmpty else { return input as? String ?? "" }
        func isOnly(_ keys: Set<String>) -> Bool { keys.isSuperset(of: input.keys) }
        if isOnly(["command", "description", "timeout", "run_in_background"]) {
            if let command = input["command"] as? String { return command }
            if let command = input["command"] as? [String] { return command.joined(separator: " ") }
        }
        if isOnly(["url", "prompt"]), let url = input["url"] as? String { return url }
        if isOnly(["file_path", "old_string", "new_string", "content", "replace_all", "offset", "limit"]), let file = input["file_path"] as? String {
            let new = (input["new_string"] ?? input["content"]) as? String
            return [file, new].compactMap { $0 }.joined(separator: "\n")
        }
        let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

/// Questions with choices from Claude Code: https://code.claude.com/docs/en/hooks#askuserquestion
public struct AgentQuestions: Equatable, Sendable {
    public struct Question: Equatable, Sendable {
        public let text: String
        public let choices: [Choice]
        public let allowsSeveral: Bool
    }

    public struct Choice: Equatable, Sendable {
        public let label: String
        public let detail: String
    }

    public let list: [Question]
    /// All the tool was given, because the reply replaces it.
    private let input: Data

    /// Nil unless every part is as documented: no answer from here is better than a wrong one.
    public init?(_ input: Any?) {
        guard let input = input as? [String: Any], let asked = input["questions"] as? [[String: Any]], !asked.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: input) else { return nil }
        var list: [Question] = []
        for question in asked {
            // Answers go by the question's text, so two the same can't be told apart.
            guard let text = question["question"] as? String, !text.isEmpty, !list.contains(where: { $0.text == text }),
                  let options = question["options"] as? [[String: Any]], !options.isEmpty,
                  let allowsSeveral = (question["multiSelect"] ?? false) as? Bool else { return nil }
            var choices: [Choice] = []
            for option in options {
                // A preview is a drawing to choose by, which only the terminal shows.
                guard let label = option["label"] as? String, !label.isEmpty, !choices.contains(where: { $0.label == label }),
                      let detail = option["description"] as? String, option["preview"] == nil else { return nil }
                choices.append(Choice(label: label, detail: detail))
            }
            list.append(Question(text: text, choices: choices, allowsSeveral: allowsSeveral))
        }
        self.list = list
        self.input = data
    }

    /// `chosen` holds the places of the choices picked, question by question. Empty, so the
    /// terminal keeps asking, unless each question has an answer.
    func reply(_ chosen: [Set<Int>]) -> String {
        guard chosen.count == list.count, var input = (try? JSONSerialization.jsonObject(with: self.input)) as? [String: Any] else { return "" }
        var answers: [String: String] = [:]
        for (question, picked) in zip(list, chosen) {
            let labels = question.choices.indices.filter { picked.contains($0) }.map { question.choices[$0].label }
            guard labels.count == 1 || (labels.count > 1 && question.allowsSeveral) else { return "" }
            answers[question.text] = labels.joined(separator: ", ")
        }
        input["answers"] = answers
        let decision: [String: Any] = ["behavior": "allow", "updatedInput": input]
        let output: [String: Any] = ["hookEventName": "PermissionRequest", "decision": decision]
        let data = try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": output], options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

public struct AgentRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var toolName: String
    public var detail: String
    /// Set when it wants a choice, not a yes or no.
    public var questions: AgentQuestions?
    /// Its terminal has been in front since it asked, so the user knows.
    public var isSeen = false

    public init(id: UUID, toolName: String, detail: String, questions: AgentQuestions? = nil) {
        self.id = id
        self.toolName = toolName
        self.detail = detail
        self.questions = questions
    }

    public var verb: String {
        switch toolName {
        case "Bash", "shell", "exec_command": "wants to run"
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch": "wants to change"
        case "WebFetch": "wants to open"
        case "AskUserQuestion": "asks"
        default: "wants to use \(toolName)"
        }
    }
}

/// One use of a tool, as its hooks told it.
public struct AgentStep: Equatable, Sendable {
    public let toolName: String
    /// First line only, and shortened: a whole new file can be in there.
    public let detail: String
    public let startedAt: Date
    public internal(set) var endedAt: Date?
    public internal(set) var hasFailed = false
    let toolUse: String?

    init(_ event: AgentEvent, at now: Date) {
        toolName = event.toolName ?? ""
        detail = String(event.detail.prefix(200).prefix { !$0.isNewline })
        startedAt = now
        toolUse = event.toolUse
    }

    func matches(_ event: AgentEvent) -> Bool {
        if let toolUse, let other = event.toolUse { return toolUse == other }
        return toolName == event.toolName && detail == AgentStep(event, at: startedAt).detail
    }

    /// What it is in plain words, short enough for beside the camera.
    public var words: String {
        let file = (detail as NSString).lastPathComponent
        // Anything more than usual arrives as JSON, which says nothing at a glance.
        let isPlain = !detail.isEmpty && !detail.hasPrefix("{")
        switch toolName {
        case "Bash", "shell", "exec_command", "local_shell": return isPlain ? "Running \(Self.command(detail))" : "Running a command"
        case "Read", "NotebookRead": return isPlain ? "Reading \(file)" : "Reading a file"
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return isPlain ? "Editing \(file)" : "Editing a file"
        case "apply_patch": return "Editing files"
        case "Grep", "Glob", "LS": return "Searching files"
        case "WebSearch", "web_search": return "Searching the web"
        case "WebFetch": return URL(string: detail)?.host().map { "Reading \($0)" } ?? "Reading a web page"
        case "Task", "Agent": return "Using a helper"
        case "TodoWrite", "TaskCreate", "TaskUpdate", "update_plan", "ExitPlanMode": return "Planning"
        case "AskUserQuestion": return "Asking you"
        case "": return "Using a tool"
        default:
            // mcp__server__tool
            let parts = toolName.components(separatedBy: "__")
            return "Using \(parts.count > 2 && parts[0] == "mcp" ? parts[1].replacingOccurrences(of: "_", with: " ") : toolName)"
        }
    }

    /// The program and what it's asked to do, without folders or settings: `cd app && FOO=1 npm test -- --watch` is "npm test".
    static func command(_ line: String) -> String {
        let last = line.components(separatedBy: "&&").first { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("cd ") } ?? line
        let words = last.split(separator: " ").drop { $0.contains("=") && !$0.hasPrefix("-") }
        guard let program = words.first else { return "a command" }
        let name = (String(program) as NSString).lastPathComponent
        guard let next = words.dropFirst().first, next.allSatisfy({ $0.isLetter || $0 == "-" || $0 == ":" }), !next.hasPrefix("-") else { return name }
        return "\(name) \(next)"
    }
}

public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum Status: Sendable { case working, needsApproval, asking, done, failed, idle }
    /// What a working one is doing. Unknown until its hooks say when a tool starts.
    public enum Phase: Equatable, Sendable { case unknown, thinking, tool(AgentStep) }

    public let id: String
    public let tool: AgentTool
    public var project: String
    public var app: String?
    public var requests: [AgentRequest] = []
    public var detail = ""
    public var updatedAt: Date
    /// When the user asked for what it's doing now. Nil when that was before we were listening.
    public internal(set) var startedAt: Date?
    public internal(set) var endedAt: Date?
    /// Oldest first, only since the last message, and only the last few.
    public internal(set) var steps: [AgentStep] = []
    /// Why it failed, in the tool's own code word.
    public internal(set) var error: String?
    var progress = Status.idle
    var tellsToolStarts = false
    static let keptSteps = 6

    public var status: Status { requests.isEmpty ? progress : .needsApproval }

    public var phase: Phase {
        guard tellsToolStarts else { return .unknown }
        return steps.last { $0.endedAt == nil }.map(Phase.tool) ?? .thinking
    }

    /// Waiting for the user, who may have seen it already.
    public var isWaiting: Bool { status == .needsApproval || status == .asking }

    /// What's happening, in plain words. Only what the hooks said: no guesses about how far along it is.
    public var words: String {
        switch status {
        case .needsApproval, .asking: "Waiting for you"
        case .done: "Done"
        case .failed: Self.words(error: error)
        case .idle: "Waiting for your next message"
        case .working:
            switch phase {
            case .tool(let step): step.words
            case .thinking: "Thinking"
            case .unknown: "Working"
            }
        }
    }

    static func words(error: String?) -> String {
        switch error {
        case "rate_limit": "Stopped: usage limit reached"
        case "authentication_failed", "oauth_org_not_allowed", "cloud_credential_error": "Stopped: it needs you to sign in again"
        case "billing_error", "account_on_hold": "Stopped: a problem with your account's billing"
        case "server_error": "Stopped: the AI service had a problem"
        case "max_output_tokens": "Stopped: its answer got too long"
        case "model_not_found": "Stopped: the chosen model isn't available"
        default: "Stopped with an error"
        }
    }

    mutating func begin(_ event: AgentEvent, now: Date) {
        steps.append(AgentStep(event, at: now))
        if steps.count > Self.keptSteps { steps.removeFirst(steps.count - Self.keptSteps) }
    }

    mutating func finish(_ event: AgentEvent, now: Date, failed: Bool = false) {
        // Without a start, its end is the first we hear of it.
        if !steps.contains(where: { $0.endedAt == nil && $0.matches(event) }) { begin(event, now: now) }
        guard let i = steps.lastIndex(where: { $0.endedAt == nil && $0.matches(event) }) else { return }
        steps[i].endedAt = now
        steps[i].hasFailed = failed
    }

    /// Nothing runs any more, whether or not its end was heard.
    mutating func finishAll(_ status: Status, now: Date) {
        for i in steps.indices where steps[i].endedAt == nil { steps[i].endedAt = now }
        progress = status
        endedAt = now
    }
}

/// Every known session, newest first. Pure: hooks go in, state comes out.
public struct AgentBoard: Equatable, Sendable {
    public private(set) var sessions: [AgentSession] = []

    public init() {}

    /// Asked as permissions, but they need a real reply. Only the terminal can take it, unless
    /// it's a choice we can read.
    private static let questions: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// `request` identifies a hook that waits for an answer. Returns the requests that no longer
    /// need one, so their hooks can be let go.
    public mutating func handle(_ event: AgentEvent, request: UUID? = nil, now: Date = Date()) -> [UUID] {
        removeOld(now: now)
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
            session.steps = []
            session.error = nil
            session.startedAt = now
            session.endedAt = nil
        case "PreToolUse":
            session.progress = .working
            session.tellsToolStarts = true
            session.endedAt = nil
            session.begin(event, now: now)
        case "PostToolUseFailure" where event.isInterrupt:
            releaseAll()
            session.finishAll(.idle, now: now)
        case "PostToolUse", "PostToolUseFailure":
            session.progress = .working
            session.detail = event.detail
            session.endedAt = nil
            session.finish(event, now: now, failed: event.name == "PostToolUseFailure")
            // Approved in the terminal: the hook isn't told, but the tool finishing says so.
            // A finished question we can't read any more is still that question.
            if let i = session.requests.firstIndex(where: { $0.toolName == event.toolName && ($0.detail == event.detail || ($0.questions != nil && event.questions == nil)) }) {
                released.append(session.requests.remove(at: i).id)
            }
        case "PermissionRequest":
            let tool = event.toolName ?? ""
            if Self.questions.contains(tool) {
                // Until it's answered, here or there: "Answer in its window" leaves it open.
                session.progress = .asking
                if let request {
                    if event.questions != nil {
                        session.requests.append(AgentRequest(id: request, toolName: tool, detail: event.detail, questions: event.questions))
                    } else {
                        released.append(request)
                    }
                }
            } else if let request {
                session.progress = .working
                session.requests.append(AgentRequest(id: request, toolName: tool, detail: event.detail))
            }
        case "Stop":
            releaseAll()
            session.finishAll(.done, now: now)
        case "StopFailure":
            releaseAll()
            session.error = event.error
            session.finishAll(.failed, now: now)
        case "Interrupt":
            releaseAll()
            session.finishAll(.idle, now: now)
        case "Notification":
            // Sent after a minute of waiting at an empty prompt. The only sign that Esc was pressed.
            if event.notification == "idle_prompt", session.status == .working || session.status == .asking { session.finishAll(.idle, now: now) }
        case "SessionEnd":
            return session.requests.map(\.id)
        default:
            break
        }
        sessions.insert(session, at: 0)
        return released
    }

    /// A tool that was killed never says goodbye. One with an open question is still there:
    /// its hook hangs up when it goes.
    public mutating func removeOld(now: Date = Date()) {
        sessions.removeAll { $0.requests.isEmpty && now.timeIntervalSince($0.updatedAt) > 6 * 3600 }
    }

    /// Answered here, or its hook went away.
    public mutating func close(_ request: UUID) {
        for i in sessions.indices { sessions[i].requests.removeAll { $0.id == request } }
    }

    /// Refused here, so the tool it asked for never runs and never reports back.
    public mutating func refuse(_ request: UUID, now: Date = Date()) {
        for i in sessions.indices {
            guard let asked = sessions[i].requests.first(where: { $0.id == request }),
                  let step = sessions[i].steps.lastIndex(where: { $0.endedAt == nil && $0.toolName == asked.toolName }) else { continue }
            sessions[i].steps[step].endedAt = now
            sessions[i].steps[step].hasFailed = true
        }
        close(request)
    }

    /// The one to show when there's room for one: waiting for the user first, then whichever was heard from last.
    public var foremost: AgentSession? { sessions.first(where: \.isWaiting) ?? sessions.first { $0.status == .working } }

    /// The user is looking at this app, so its sessions needn't call for attention.
    public mutating func markSeen(app: String) {
        for i in sessions.indices where sessions[i].app == app {
            for j in sessions[i].requests.indices { sessions[i].requests[j].isSeen = true }
        }
    }
}

public enum AgentAnswer: Sendable {
    case allow, deny
    /// The places of the choices picked, question by question.
    case choices(AgentQuestions, [Set<Int>])
    /// Say nothing, so the tool asks in the terminal as usual.
    case askInTerminal

    /// The same reply works for Claude Code and Codex. Only Claude Code asks questions.
    public var reply: String {
        switch self {
        case .allow: #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
        case .deny: #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The user said no in UltiNotch."}}}"#
        case .choices(let questions, let chosen): questions.reply(chosen)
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

    /// Whether what's installed also reports each step. Connections made by an older UltiNotch don't.
    public static func reportsSteps(in settings: Data?) -> Bool {
        let root = settings.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        guard let event = (root?["hooks"] as? [String: Any])?["PreToolUse"],
              let data = try? JSONSerialization.data(withJSONObject: event, options: .withoutEscapingSlashes) else { return false }
        return String(decoding: data, as: UTF8.self).contains(address)
    }

    public static func adding(_ tool: AgentTool, to settings: Data?, socket: String, tellsFailures: Bool = false) throws -> Data {
        var root = try removingOurs(settings)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for event in tool.events(tellsFailures: tellsFailures) {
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
