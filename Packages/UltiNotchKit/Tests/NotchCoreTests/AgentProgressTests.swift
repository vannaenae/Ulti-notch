import Foundation
import Testing
@testable import NotchCore

@Suite("Agent progress")
struct AgentProgressTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func event(_ name: String, _ tool: String? = nil, _ detail: String = "", use: String? = nil, from agent: AgentTool = .claude) -> AgentEvent {
        var event = AgentEvent(tool: agent, session: "s", name: name, project: "my-app", toolName: tool, detail: detail)
        event.toolUse = use
        return event
    }

    @Test func thinkingThenAToolThenDone() throws {
        var board = AgentBoard()
        _ = board.handle(event("UserPromptSubmit"), now: start)
        // Nothing has said yet that it would tell us about tools.
        #expect(board.sessions[0].phase == .unknown && board.sessions[0].words == "Working")
        _ = board.handle(event("PreToolUse", "Bash", "npm test", use: "1"), now: start + 5)
        #expect(board.sessions[0].words == "Running npm test" && board.sessions[0].startedAt == start)
        _ = board.handle(event("PostToolUse", "Bash", "npm test", use: "1"), now: start + 9)
        #expect(board.sessions[0].phase == .thinking && board.sessions[0].words == "Thinking")
        #expect(board.sessions[0].steps.map(\.endedAt) == [start + 9])
        _ = board.handle(event("Stop"), now: start + 12)
        #expect(board.sessions[0].status == .done && board.sessions[0].endedAt == start + 12)
        // A new message starts the clock and the steps again.
        _ = board.handle(event("UserPromptSubmit"), now: start + 60)
        #expect(board.sessions[0].steps.isEmpty && board.sessions[0].startedAt == start + 60 && board.sessions[0].endedAt == nil)
    }

    @Test func twoToolsAtOnce() {
        var board = AgentBoard()
        _ = board.handle(event("PreToolUse", "Read", "/a/One.swift", use: "1"), now: start)
        _ = board.handle(event("PreToolUse", "Read", "/a/Two.swift", use: "2"), now: start)
        #expect(board.sessions[0].words == "Reading Two.swift")
        _ = board.handle(event("PostToolUse", "Read", "/a/Two.swift", use: "2"), now: start + 1)
        #expect(board.sessions[0].words == "Reading One.swift")
        // Joined halfway, so nobody knows when it began.
        #expect(board.sessions[0].startedAt == nil)
    }

    @Test func aToolThatFailsIsNotTheEnd() {
        var board = AgentBoard()
        _ = board.handle(event("PreToolUse", "Bash", "make", use: "1"), now: start)
        _ = board.handle(event("PostToolUseFailure", "Bash", "make", use: "1"), now: start + 1)
        #expect(board.sessions[0].status == .working && board.sessions[0].steps[0].hasFailed)
        // Esc does end it.
        var escape = event("PostToolUseFailure", "Bash", "make", use: "2")
        escape.isInterrupt = true
        _ = board.handle(escape, now: start + 2)
        #expect(board.sessions[0].status == .idle)
    }

    @Test func aFailedTurnSaysWhy() throws {
        let json = #"{"session_id":"s","hook_event_name":"StopFailure","error":"rate_limit","last_assistant_message":"API Error"}"#
        var board = AgentBoard()
        _ = board.handle(event("PreToolUse", "Bash", "make"), now: start)
        _ = board.handle(try #require(AgentEvent(tool: .claude, app: nil, json: Data(json.utf8))), now: start + 1)
        #expect(board.sessions[0].status == .failed && board.sessions[0].words == "Stopped: usage limit reached")
        #expect(board.sessions[0].steps.allSatisfy { $0.endedAt != nil })
        // Trying again clears it.
        _ = board.handle(event("UserPromptSubmit"), now: start + 2)
        #expect(board.sessions[0].status == .working && board.sessions[0].error == nil)
    }

    /// Connected by an older UltiNotch: it can't tell thinking from a tool, so it says neither.
    @Test func withoutStartsItOnlySaysWorking() {
        var board = AgentBoard()
        _ = board.handle(event("UserPromptSubmit", from: .codex), now: start)
        _ = board.handle(event("PostToolUse", "shell", "ls", from: .codex), now: start)
        #expect(board.sessions[0].phase == .unknown && board.sessions[0].words == "Working" && board.sessions[0].steps.map(\.words) == ["Running ls"])
    }

    @Test func waitingComesBeforeWorking() {
        var board = AgentBoard()
        let request = UUID()
        _ = board.handle(event("PreToolUse", "Bash", "rm -r x"), now: start)
        _ = board.handle(event("PermissionRequest", "Bash", "rm -r x"), request: request, now: start)
        _ = board.handle(AgentEvent(tool: .codex, session: "other", name: "UserPromptSubmit"), now: start + 5)
        #expect(board.foremost?.id == "s" && board.foremost?.words == "Waiting for you")
        board.refuse(request, now: start + 6)
        #expect(board.foremost?.id == "other")
        #expect(board.sessions.first { $0.id == "s" }?.phase == .thinking)
    }

    @Test func onlyTheLastFewStepsAreKept() {
        var board = AgentBoard()
        for i in 0..<50 { _ = board.handle(event("PreToolUse", "Write", "/a/\(i).txt\n" + String(repeating: "x", count: 9_000), use: "\(i)"), now: start) }
        #expect(board.sessions[0].steps.count == AgentSession.keptSteps)
        #expect(board.sessions[0].steps.last?.detail == "/a/49.txt")
    }

    @Test(arguments: [("Bash", "cd app && FOO=1 npm test -- --watch", "Running npm test"), ("Bash", "/usr/bin/git push origin main", "Running git push"),
                      ("Bash", "ls -la", "Running ls"), ("Bash", #"{"command":"ls","x":1}"#, "Running a command"), ("Bash", "", "Running a command"),
                      ("WebFetch", "https://example.com/a", "Reading example.com"), ("mcp__my_server__do_it", "{}", "Using my server"),
                      ("Grep", #"{"pattern":"x"}"#, "Searching files"), ("Edit", "/x/App.swift", "Editing App.swift"), ("Mystery", "", "Using Mystery")])
    func stepsInPlainWords(tool: String, detail: String, words: String) {
        #expect(AgentStep(event("PreToolUse", tool, detail), at: start).words == words)
    }

    @Test func failuresOnlyWhereTheVersionHasThem() throws {
        #expect(AgentTool.tellsFailures(version: "2.1.78 (Claude Code)") && AgentTool.tellsFailures(version: "3.0.0"))
        for old in ["2.1.77 (Claude Code)", "1.0.128", "", "nonsense", "2.1"] { #expect(!AgentTool.tellsFailures(version: old)) }
        func names(_ data: Data) throws -> Set<String> {
            let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            return Set(try #require(root["hooks"] as? [String: Any]).keys)
        }
        let old = try AgentHooks.adding(.claude, to: nil, socket: "/s"), new = try AgentHooks.adding(.claude, to: nil, socket: "/s", tellsFailures: true)
        #expect(try names(new).subtracting(names(old)) == ["PostToolUseFailure", "StopFailure"])
        #expect(try names(AgentHooks.adding(.codex, to: nil, socket: "/s", tellsFailures: true)).isDisjoint(with: AgentTool.failures))
        #expect(AgentHooks.reportsSteps(in: old) && !AgentHooks.reportsSteps(in: Data(#"{"hooks":{"PreToolUse":[]}}"#.utf8)) && !AgentHooks.reportsSteps(in: nil))
        // The newer ones go again too.
        #expect(!AgentHooks.isInstalled(in: try AgentHooks.removing(from: new)))
    }

    @Test func limitsAtAGlance() {
        #expect(ClaudeUsage.level(79.4) == .calm && ClaudeUsage.level(80) == .near && ClaudeUsage.level(99.6) == .near && ClaudeUsage.level(100) == .reached)
        #expect(ClaudeUsage.level(60, near: 50) == .near && ClaudeUsage.level(60, near: 0) == .calm)
        let usage = ClaudeUsage(session: nil, week: nil, updatedAt: start)
        #expect(!usage.isStale(at: start + 299) && usage.isStale(at: start + 301))
        func left(_ seconds: Double) -> String { ClaudeUsage.countdown(to: start + seconds, now: start) }
        #expect([left(30), left(840), left(8_040), left(7_200), left(277_200), left(-5)] == ["1m", "14m", "2h 14m", "2h", "3d 5h", "0m"])
    }
}
