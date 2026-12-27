import Foundation

/// Tokens Claude Code or Codex used on this Mac. Chats on claude.ai or chatgpt.com and cloud
/// sessions leave nothing on the Mac, so they aren't in it.
public struct AgentTokens: Equatable, Sendable {
    /// Everything it read, `cached` included.
    public var input = 0
    public var output = 0
    /// The part of `input` it had read before, which costs far less.
    public var cached = 0

    public init(input: Int = 0, output: Int = 0, cached: Int = 0) {
        self.input = input
        self.output = output
        self.cached = cached
    }

    static func += (a: inout AgentTokens, b: AgentTokens) {
        a.input += b.input
        a.output += b.output
        a.cached += b.cached
    }
}

/// One conversation from its start, with everything its helpers used.
public struct AgentConversation: Identifiable, Equatable, Sendable {
    public let id: String
    public let tool: AgentTool
    public var name: String?
    public var project: String
    public var tokens: AgentTokens
    /// Dollars at API prices, nil when nobody said. A subscription doesn't charge per conversation.
    public var cost: Double?
    public var updatedAt: Date

    public init(id: String, tool: AgentTool, name: String?, project: String, tokens: AgentTokens, cost: Double?, updatedAt: Date) {
        self.id = id
        self.tool = tool
        self.name = name
        self.project = project
        self.tokens = tokens
        self.cost = cost
        self.updatedAt = updatedAt
    }
}

/// Reads the lines both tools write down. Only ids, times, numbers and the conversation's name
/// and folder are kept, never what was said.
public struct AgentUsageLog: Sendable {
    private struct Answer: Sendable {
        var session: String
        var tool: AgentTool
        var date: Date
        var tokens: AgentTokens
        var cost: Double?
    }

    // ponytail: kept until the app quits, about 200 bytes an answer.
    private var answers: [String: Answer] = [:]
    /// Given by the user, which wins over one the tool made up.
    private var chosenNames: [String: String] = [:]
    private var madeUpNames: [String: String] = [:]
    /// Claude Code's own sums.
    private var costs: [String: Double] = [:]
    private var projects: [String: String] = [:]
    /// Which conversation a Codex file is, and the model it's on.
    private var codexSessions: [String: String] = [:]
    private var codexModels: [String: String] = [:]
    /// The conversation a Codex file's answers were first given in, which differs in a copy.
    private var codexOrigins: [String: String] = [:]
    /// Conversations that were copied. Without them a copy's answers would look new.
    public private(set) var copiedFrom: Set<String> = []
    /// How much of the Codex plan was used when it last said so.
    // ponytail: a copied conversation can repeat an old number as if it were new, until its next answer.
    public private(set) var codexLimits: ClaudeUsage?

    public init() {}

    public var names: [String: String] { madeUpNames.merging(chosenNames) { $1 } }

    /// `file` tells Codex's conversations apart: its lines don't say which one they're from.
    public mutating func add(line: Data, tool: AgentTool, file: String = "") {
        // Most lines are long and hold nothing we want. Looking for a word is much quicker than reading them.
        func has(_ word: String) -> Bool { line.range(of: Data(word.utf8)) != nil }
        let isWorthReading = tool == .claude
            ? has(#""usage""#) || (line.count < 20_000 && (has(#"-title""#) || has(#""cost-state""#)))
            : has(#""token_count""#) || has(#""turn_context""#) || has(#""session_meta""#) || has(#""thread_name""#)
        guard isWorthReading, let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        if tool == .claude { addClaude(json) } else { addCodex(json, file) }
    }

    /// What Claude Code tells its status line, as it goes.
    public mutating func add(statusLine: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: statusLine) as? [String: Any], let session = json["session_id"] as? String else { return }
        setName(json["session_name"], of: session, in: \.madeUpNames)
        setCost((json["cost"] as? [String: Any])?["total_cost_usd"], of: session)
    }

    private mutating func setName(_ name: Any?, of session: String, in names: WritableKeyPath<AgentUsageLog, [String: String]>) {
        guard let name = (name as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        self[keyPath: names][session] = name.isEmpty ? nil : name
    }

    /// It only grows, and the two places it's read from take turns being behind.
    private mutating func setCost(_ cost: Any?, of session: String) {
        if let cost = cost as? Double, cost > 0 { costs[session] = max(cost, costs[session] ?? 0) }
    }

    private static func date(_ json: [String: Any]) -> Date? {
        guard let time = json["timestamp"] as? String else { return nil }
        return (try? Date(time, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(time, strategy: .iso8601))
    }

    private mutating func setProject(_ folder: Any?, of session: String) {
        if projects[session] == nil, let folder = folder as? String { projects[session] = URL(fileURLWithPath: folder).lastPathComponent }
    }

    /// Each answer is written once per part, repeating the same numbers, so answers are told
    /// apart by their id: https://code.claude.com/docs/en/agent-sdk/cost-tracking
    private mutating func addClaude(_ json: [String: Any]) {
        let session = json["sessionId"] as? String ?? ""
        switch json["type"] as? String {
        case "custom-title": setName(json["customTitle"], of: session, in: \.chosenNames)
        case "ai-title": setName(json["aiTitle"], of: session, in: \.madeUpNames)
        case "cost-state": setCost(json["totalCostUSD"], of: session)
        case "assistant":
            guard let message = json["message"] as? [String: Any], let id = message["id"] as? String,
                  let usage = message["usage"] as? [String: Any], let date = Self.date(json) else { return }
            func number(_ key: String) -> Int { max(0, usage[key] as? Int ?? 0) }
            let cached = number("cache_read_input_tokens")
            let input = number("input_tokens") + number("cache_creation_input_tokens") + cached
            let old = answers[id]
            answers[id] = Answer(session: old?.session ?? session, tool: .claude, date: min(date, old?.date ?? date), tokens: AgentTokens(
                input: max(input, old?.tokens.input ?? 0), output: max(number("output_tokens"), old?.tokens.output ?? 0), cached: max(cached, old?.tokens.cached ?? 0)))
            setProject(json["cwd"], of: session)
        default: break
        }
    }

    /// https://github.com/openai/codex: codex-rs/protocol/src/protocol.rs and codex-rs/rollout.
    private mutating func addCodex(_ json: [String: Any], _ file: String) {
        // Its list of names, which holds the ones the user or the Codex app gave.
        if let session = json["id"] as? String, json["thread_name"] != nil { return setName(json["thread_name"], of: session, in: \.chosenNames) }
        guard let payload = json["payload"] as? [String: Any] else { return }
        switch json["type"] as? String {
        case "session_meta":
            // The first is its own. A copied conversation repeats the original's after it.
            let original = payload["forked_from_id"] as? String
            if let original { copiedFrom.insert(original) }
            codexOrigins[file] = original ?? payload["id"] as? String
            guard codexSessions[file] == nil, let session = (payload["session_id"] ?? payload["id"]) as? String else { return }
            codexSessions[file] = session
            setProject(payload["cwd"], of: session)
        case "turn_context":
            codexModels[file] = payload["model"] as? String
        case "event_msg":
            guard payload["type"] as? String == "token_count", let date = Self.date(json) else { return }
            // First, as they can come without `info`. A model with a limit of its own has another id.
            if let limits = payload["rate_limits"] as? [String: Any], limits["limit_id"] as? String ?? "codex" == "codex",
               date >= codexLimits?.updatedAt ?? .distantPast, let new = ClaudeUsage(codex: limits, at: date) { codexLimits = new }
            guard let session = codexSessions[file], let info = payload["info"] as? [String: Any], let last = info["last_token_usage"] as? [String: Any],
                  let total = (info["total_token_usage"] as? [String: Any])?["total_tokens"] as? Int else { return }
            func number(_ key: String) -> Int { max(0, last[key] as? Int ?? 0) }
            // Written again whenever the limits change, and into every copy of the conversation.
            // The running total only moves with a new answer, so together these name one.
            let id = "\(codexOrigins[file] ?? file) \(total) \(number("input_tokens")) \(number("cached_input_tokens")) \(number("output_tokens"))"
            if let old = answers[id], old.date <= date { return }
            let tokens = AgentTokens(input: number("input_tokens"), output: number("output_tokens"), cached: number("cached_input_tokens"))
            answers[id] = Answer(session: session, tool: .codex, date: date, tokens: tokens,
                                 cost: codexModels[file].flatMap(CodexPrice.of)?.cost(tokens, written: number("cache_write_input_tokens")))
        default: break
        }
    }

    public func total(of tools: [AgentTool] = AgentTool.allCases, since start: Date) -> AgentTokens {
        answers.values.reduce(into: AgentTokens()) { if $1.date >= start, tools.contains($1.tool) { $0 += $1.tokens } }
    }

    /// Those used since a moment, newest first.
    public func conversations(of tools: [AgentTool] = AgentTool.allCases, since start: Date) -> [AgentConversation] {
        var found: [String: AgentConversation] = [:]
        let known = names
        for answer in answers.values where !answer.session.isEmpty && tools.contains(answer.tool) {
            var new = found[answer.session] ?? AgentConversation(
                id: answer.session, tool: answer.tool, name: known[answer.session], project: projects[answer.session] ?? "", tokens: AgentTokens(),
                cost: answer.tool == .claude ? costs[answer.session] : 0, updatedAt: answer.date)
            new.tokens += answer.tokens
            new.updatedAt = max(new.updatedAt, answer.date)
            // One answer without a price and the sum would be too low, so there's none.
            if answer.tool == .codex { new.cost = new.cost.flatMap { sum in answer.cost.map { sum + $0 } } }
            found[answer.session] = new
        }
        return found.values.filter { $0.updatedAt >= start }.sorted { $0.updatedAt > $1.updatedAt }
    }
}

/// Codex counts tokens but not money. OpenAI's standard API prices, in dollars per million
/// tokens, as of December 2026: https://developers.openai.com/api/docs/pricing
/// A model that isn't here shows its tokens only.
struct CodexPrice {
    let input: Double, cached: Double, output: Double

    static func of(_ model: String) -> CodexPrice? {
        switch model {
        case "gpt-6.3-astra", "gpt-6.2-astra": CodexPrice(input: 8, cached: 0.4, output: 40)
        case "gpt-6-astra": CodexPrice(input: 10, cached: 1, output: 50)
        case "gpt-6.2-sol", "gpt-6.1-sol": CodexPrice(input: 2, cached: 0.1, output: 10)
        case "gpt-6-sol": CodexPrice(input: 2, cached: 0.2, output: 10)
        case "gpt-6.1-terra": CodexPrice(input: 1, cached: 0.05, output: 5)
        case "gpt-6-luna": CodexPrice(input: 0.1, cached: 0.01, output: 0.5)
        case "gpt-5.6", "gpt-5.6-sol", "gpt-5.5": CodexPrice(input: 5, cached: 0.5, output: 30)
        case "gpt-5.6-terra": CodexPrice(input: 2, cached: 0.2, output: 12)
        case "gpt-5.6-luna": CodexPrice(input: 0.2, cached: 0.02, output: 1.2)
        case "gpt-5.4": CodexPrice(input: 2.5, cached: 0.25, output: 15)
        case "gpt-5.4-mini": CodexPrice(input: 0.75, cached: 0.075, output: 4.5)
        case "gpt-5.3-codex", "gpt-5.2-codex", "gpt-5.2": CodexPrice(input: 1.75, cached: 0.175, output: 14)
        default: nil
        }
    }

    /// `written` went into the cache, which costs a quarter more. Long questions cost double.
    func cost(_ tokens: AgentTokens, written: Int) -> Double {
        let isLong = tokens.input > 272_000
        let new = Double(max(0, tokens.input - tokens.cached - written))
        let read = (new + Double(written) * 1.25) * input + Double(tokens.cached) * cached
        return (read * (isLong ? 2 : 1) + Double(tokens.output) * output * (isLong ? 1.5 : 1)) / 1_000_000
    }
}
