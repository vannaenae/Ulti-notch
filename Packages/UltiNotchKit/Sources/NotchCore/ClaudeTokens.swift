import Foundation

/// Tokens Claude Code used on this Mac, from the conversation history it keeps here. Chats on
/// claude.ai and cloud sessions leave nothing on the Mac, so they aren't in it.
public struct ClaudeTokens: Equatable, Sendable {
    /// Everything Claude read, `cached` included.
    public var input = 0
    public var output = 0
    /// The part of `input` it had read before, which costs far less.
    public var cached = 0

    public init(input: Int = 0, output: Int = 0, cached: Int = 0) {
        self.input = input
        self.output = output
        self.cached = cached
    }
}

/// Adds up history lines. Each answer is written once per part, repeating the same numbers, so
/// answers are told apart by their id: https://code.claude.com/docs/en/agent-sdk/cost-tracking
public struct ClaudeTokenCount: Sendable {
    private struct Answer: Sendable {
        var date: Date
        var tokens: ClaudeTokens
    }

    private var answers: [String: Answer] = [:]

    public init() {}

    /// Only ids, times and numbers are kept, never what was said.
    public mutating func add(line: Data) {
        // Most lines are long and hold no numbers. Looking for the word is much quicker than reading them.
        guard line.range(of: Data(#""usage""#.utf8)) != nil,
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any], json["type"] as? String == "assistant",
              let message = json["message"] as? [String: Any], let id = message["id"] as? String, let usage = message["usage"] as? [String: Any],
              let time = json["timestamp"] as? String,
              let date = (try? Date(time, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(time, strategy: .iso8601)) else { return }
        func number(_ key: String) -> Int { max(0, usage[key] as? Int ?? 0) }
        let cached = number("cache_read_input_tokens")
        let new = ClaudeTokens(input: number("input_tokens") + number("cache_creation_input_tokens") + cached, output: number("output_tokens"), cached: cached)
        let old = answers[id]
        answers[id] = Answer(date: min(date, old?.date ?? date), tokens: ClaudeTokens(
            input: max(new.input, old?.tokens.input ?? 0), output: max(new.output, old?.tokens.output ?? 0), cached: max(new.cached, old?.tokens.cached ?? 0)))
    }

    /// The total since a moment. Forgets what came before it.
    public mutating func total(since start: Date) -> ClaudeTokens {
        answers = answers.filter { $0.value.date >= start }
        return answers.values.reduce(into: ClaudeTokens()) {
            $0.input += $1.tokens.input
            $0.output += $1.tokens.output
            $0.cached += $1.tokens.cached
        }
    }
}
