import Foundation
import Testing
@testable import NotchCore

@Suite("Developer tools")
struct DeveloperToolsTests {
    private func event(_ name: String, _ tool: String? = nil, _ detail: String = "", session: String = "s") -> AgentEvent {
        AgentEvent(tool: .claude, session: session, name: name, project: "my-app", app: "com.apple.Terminal", toolName: tool, detail: detail)
    }

    @Test func aSessionFromStartToFinish() {
        var board = AgentBoard()
        let request = UUID()
        #expect(board.handle(event("UserPromptSubmit")).isEmpty)
        #expect(board.sessions.first?.status == .working)
        #expect(board.handle(event("PermissionRequest", "Bash", "npm test"), request: request).isEmpty)
        #expect(board.sessions.first?.status == .needsApproval)
        board.close(request)
        #expect(board.sessions.first?.status == .working)
        _ = board.handle(event("Stop"))
        #expect(board.sessions.first?.status == .done)
        _ = board.handle(event("SessionEnd"))
        #expect(board.sessions.isEmpty)
    }

    @Test func approvingInTheTerminalClearsOnlyThatRequest() {
        var board = AgentBoard()
        let a = UUID(), b = UUID()
        _ = board.handle(event("PermissionRequest", "Bash", "one"), request: a)
        _ = board.handle(event("PermissionRequest", "Bash", "two"), request: b)
        #expect(board.handle(event("PostToolUse", "Read", "file")).isEmpty)
        #expect(board.sessions[0].requests.map(\.id) == [a, b])
        #expect(board.handle(event("PostToolUse", "Bash", "two")) == [b])
        #expect(board.handle(event("Stop")) == [a])
    }

    @Test func questionsAreLeftToTheTerminal() {
        var board = AgentBoard()
        let request = UUID()
        #expect(board.handle(event("PermissionRequest", "AskUserQuestion"), request: request) == [request])
        #expect(board.sessions[0].status == .asking)
        _ = board.handle(event("PostToolUse", "AskUserQuestion"))
        #expect(board.sessions[0].status == .working)
    }

    /// What Claude Code sends with its questions, whole.
    private func asking(_ questions: String, _ name: String = "PermissionRequest", more: String = "") throws -> AgentEvent {
        try #require(AgentEvent(tool: .claude, app: nil, json: Data(#"{"session_id":"s","hook_event_name":"\#(name)","cwd":"/x/my-app","tool_name":"AskUserQuestion","tool_input":{"questions":[\#(questions)]\#(more)}}"#.utf8)))
    }

    private let framework = #"{"question":"Which \"framework\"?","header":"Framework","options":[{"label":"React 🚀","description":"Component library"},{"label":"Vue \"3\"","description":"Progressive"}],"multiSelect":false}"#
    private let parts = #"{"question":"Which parts?","header":"Parts","options":[{"label":"Intro","description":"Start"},{"label":"Middle","description":""},{"label":"End","description":"Finish"}],"multiSelect":true}"#

    @Test func answersQuestionsAsDocumented() throws {
        let questions = try #require(try asking("\(framework),\(parts)", more: #","metadata":{"source":"x/y"}"#).questions)
        #expect(questions.list.map(\.text) == [#"Which "framework"?"#, "Which parts?"] && questions.list.map(\.allowsSeveral) == [false, true])
        #expect(questions.list[0].choices[1] == .init(label: #"Vue "3""#, detail: "Progressive"))
        // The questions and anything else go back as they came, with the answers beside them.
        let expected = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow","updatedInput":{"questions":[\#(framework),\#(parts)],"metadata":{"source":"x/y"},"answers":{"Which \"framework\"?":"React 🚀","Which parts?":"Intro, End"}}}}}"#
        let reply = AgentAnswer.choices(questions, [[0], [2, 0]]).reply
        let documented = try #require(JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary)
        #expect(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? NSDictionary == documented)
        // Anything unanswered or impossible is left to the terminal.
        for chosen: [Set<Int>] in [[], [[0]], [[0], []], [[0, 1], [0]], [[7], [0]]] { #expect(AgentAnswer.choices(questions, chosen).reply.isEmpty) }
    }

    @Test func questionsItCantReadStayInTheTerminal() throws {
        #expect(try asking(framework.replacingOccurrences(of: #","multiSelect":false"#, with: "")).questions?.list.first?.allowsSeveral == false)
        for (old, new) in [(#""question":"#, #""ask":"#), (#""label":"React 🚀""#, #""label":5"#), (#""description":"Progressive""#, #""text":"""#), (":false", #":"no""#),
                           ("React 🚀", #"Vue \"3\""#), (#""description":"Progressive""#, #""description":"","preview":"+--+""#)] {
            #expect(framework.contains(old))
            let event = try asking(framework.replacingOccurrences(of: old, with: new))
            #expect(event.questions == nil)
            var board = AgentBoard()
            let request = UUID()
            #expect(board.handle(event, request: request) == [request])
            #expect(board.sessions[0].status == .asking && board.sessions[0].requests.isEmpty)
        }
        #expect(try asking("").questions == nil)
        #expect(try asking("\(framework),\(framework)").questions == nil)
    }

    @Test func answeringAQuestionInTheTerminalClearsIt() throws {
        var board = AgentBoard()
        let a = UUID(), b = UUID()
        let first = try asking(framework), second = try asking(parts)
        #expect(board.handle(first, request: a).isEmpty)
        #expect(board.handle(second, request: b).isEmpty)
        #expect(board.sessions[0].status == .needsApproval && board.sessions[0].requests[0].verb == "asks" && board.sessions[0].requests[0].detail == #"Which "framework"?"#)
        // It comes back with the answers added.
        let answered = try asking(parts, "PostToolUse", more: #","answers":{"Which parts?":"Intro"}"#)
        #expect(board.handle(answered) == [b])
        // Or in a way we can't read.
        #expect(board.handle(event("PostToolUse", "AskUserQuestion", "{}")) == [a])
        #expect(board.sessions[0].status == .working)
        // Left for its window, it's still open.
        _ = board.handle(first, request: a)
        board.close(a)
        #expect(board.sessions[0].status == .asking)
    }

    @Test func escapeAndForgottenSessions() {
        var board = AgentBoard()
        _ = board.handle(event("UserPromptSubmit"), now: Date(timeIntervalSince1970: 0))
        var idle = event("Notification")
        idle.notification = "idle_prompt"
        _ = board.handle(idle, now: Date(timeIntervalSince1970: 60))
        #expect(board.sessions[0].status == .idle)
        _ = board.handle(event("UserPromptSubmit", session: "new"), now: Date(timeIntervalSince1970: 30_000))
        #expect(board.sessions.map(\.id) == ["new"])
        // Opening the page looks too, without waiting for a tool to say something.
        board.removeOld(now: Date(timeIntervalSince1970: 30_060))
        #expect(board.sessions.map(\.id) == ["new"])
        board.removeOld(now: Date(timeIntervalSince1970: 60_000))
        #expect(board.sessions.isEmpty)
        // A question left open overnight can still be answered. Once its hook is gone, so is the session.
        let request = UUID()
        _ = board.handle(event("PermissionRequest", "Bash"), request: request, now: Date(timeIntervalSince1970: 60_000))
        board.removeOld(now: Date(timeIntervalSince1970: 90_000))
        #expect(board.sessions.count == 1)
        board.close(request)
        board.removeOld(now: Date(timeIntervalSince1970: 90_000))
        #expect(board.sessions.isEmpty)
    }

    @Test func seenOnlyInItsOwnApp() {
        var board = AgentBoard()
        _ = board.handle(event("PermissionRequest", "Bash", "x"), request: UUID())
        board.markSeen(app: "com.apple.Safari")
        #expect(!board.sessions[0].requests[0].isSeen)
        board.markSeen(app: "com.apple.Terminal")
        #expect(board.sessions[0].requests[0].isSeen)
    }

    @Test func readsHookInput() throws {
        let json = #"{"session_id":"1","hook_event_name":"PermissionRequest","cwd":"/Users/me/my-app","tool_name":"Bash","tool_input":{"command":"rm -rf build","description":"Clean"}}"#
        let event = try #require(AgentEvent(tool: .codex, app: "", json: Data(json.utf8)))
        #expect(event.project == "my-app" && event.detail == "rm -rf build" && event.app == nil)
        #expect(AgentEvent.describe(["file_path": "/a.txt", "new_string": "hi"]) == "/a.txt\nhi")
        #expect(AgentEvent.describe(["b": 1, "a": "x/y"]) == #"{"a":"x/y","b":1}"#)
        // Anything beyond the usual is shown, not left out.
        #expect(AgentEvent.describe(["command": "ls", "timeout": 5]) == "ls")
        #expect(AgentEvent.describe(["command": "ls", "dangerouslyDisableSandbox": true]) == #"{"command":"ls","dangerouslyDisableSandbox":true}"#)
        #expect(AgentEvent.describe(["url": "https://a.b", "prompt": "Sum it up"]) == "https://a.b")
        #expect(AgentEvent.describe(["url": "https://a.b", "method": "DELETE"]) == #"{"method":"DELETE","url":"https://a.b"}"#)
        #expect(AgentEvent.describe(["file_path": "/a.txt", "edits": ["x"]]) == #"{"edits":["x"],"file_path":"/a.txt"}"#)
        #expect(AgentEvent(tool: .claude, app: nil, json: Data("[]".utf8)) == nil)
        for answer in [AgentAnswer.allow, .deny] {
            #expect((try? JSONSerialization.jsonObject(with: Data(answer.reply.utf8))) != nil)
        }
    }

    @Test func hooksKeepTheUsersSettings() throws {
        let mine = Data(#"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.utf8)
        let added = try AgentHooks.adding(.claude, to: mine, socket: "/tmp/it's here/a.sock")
        #expect(AgentHooks.isInstalled(in: added) && !AgentHooks.isInstalled(in: mine))
        #expect(try AgentHooks.adding(.claude, to: added, socket: "/tmp/it's here/a.sock") == added)
        let before = try JSONSerialization.jsonObject(with: mine) as? NSDictionary
        #expect(try JSONSerialization.jsonObject(with: AgentHooks.removing(from: added)) as? NSDictionary == before)
        #expect(throws: AgentHooks.NotReadable.self) { try AgentHooks.adding(.claude, to: Data("{ // comment".utf8), socket: "") }
        #expect(AgentHooks.isInstalled(in: try AgentHooks.adding(.codex, to: nil, socket: "/s")))
    }

    @Test func statusLineIsSharedAndGivenBack() throws {
        let mine = Data(#"{"statusLine":{"type":"command","command":"~/line.sh # mine","padding":2}}"#.utf8)
        let added = try AgentHooks.adding(.claude, to: mine, socket: "/tmp/a.sock")
        #expect(AgentHooks.reportsUsage(in: added) && !AgentHooks.reportsUsage(in: mine))
        #expect(try AgentHooks.adding(.claude, to: added, socket: "/tmp/a.sock") == added)
        let before = try JSONSerialization.jsonObject(with: mine) as? NSDictionary
        #expect(try JSONSerialization.jsonObject(with: AgentHooks.removing(from: added)) as? NSDictionary == before)
        // None before, none after. And Codex has no status line to use.
        #expect(try JSONSerialization.jsonObject(with: AgentHooks.removing(from: AgentHooks.adding(.claude, to: nil, socket: "/s"))) as? NSDictionary == [:])
        #expect(!AgentHooks.reportsUsage(in: try AgentHooks.adding(.codex, to: nil, socket: "/s")))
        #expect(AgentHooks.areSwitchedOff(in: Data(#"{"disableAllHooks":true}"#.utf8)) && !AgentHooks.areSwitchedOff(in: mine))
    }

    @Test func editedStatusLineStaysTheirs() throws {
        let added = try AgentHooks.adding(.claude, to: nil, socket: "/tmp/a.sock")
        var root = try #require(try JSONSerialization.jsonObject(with: added) as? [String: Any])
        var line = try #require(root["statusLine"] as? [String: Any])
        line["command"] = try #require(line["command"] as? String) + "; ~/line.sh"
        root["statusLine"] = line
        let edited = try JSONSerialization.data(withJSONObject: root)
        let left = try AgentHooks.removing(from: edited)
        #expect(try JSONSerialization.jsonObject(with: left) as? NSDictionary == ["statusLine": line] as NSDictionary)
        #expect(!AgentHooks.isInstalled(in: left))
        // Connecting again doesn't wrap it a second time.
        let again = try JSONSerialization.jsonObject(with: AgentHooks.adding(.claude, to: left, socket: "/tmp/a.sock")) as? [String: Any]
        #expect(again?["statusLine"] as? NSDictionary == line as NSDictionary)
    }

    @Test func readsClaudeUsage() throws {
        func usage(_ session: Int, _ sessionReset: Int, week: Int = 41) throws -> ClaudeUsage {
            try #require(ClaudeUsage(statusLine: Data(#"{"rate_limits":{"five_hour":{"used_percentage":\#(session),"resets_at":\#(sessionReset)},"seven_day":{"used_percentage":\#(week).5,"resets_at":900000}}}"#.utf8)))
        }
        let first = try usage(20, 10_000)
        #expect(first.session?.percent == 20 && first.week?.percent == 41.5 && first.week?.resetsAt == Date(timeIntervalSince1970: 900_000))
        // An idle session repeating an old number doesn't win; a new window does.
        #expect(first.merged(with: try usage(12, 10_000)).session?.percent == 20)
        #expect(first.merged(with: try usage(35, 10_060)).session?.percent == 35)
        #expect(first.merged(with: try usage(3, 28_000)).session?.percent == 3)
        #expect(try usage(3, 28_000).merged(with: first).session?.percent == 3)
        #expect(first.current(at: Date(timeIntervalSince1970: 20_000))?.session == nil)
        #expect(first.current(at: Date(timeIntervalSince1970: 20_000))?.week != nil)
        #expect(first.current(at: Date(timeIntervalSince1970: 1_000_000)) == nil)
        // No plan, or no answer yet.
        #expect(ClaudeUsage(statusLine: Data(#"{"session_id":"1"}"#.utf8)) == nil)
        #expect(ClaudeUsage(statusLine: Data(#"{"rate_limits":{}}"#.utf8)) == nil)
    }

    @Test func understandsWhatClaudeCodeSaysAboutThePlan() throws {
        func plan(_ answer: String) -> ClaudePlan {
            ClaudePlan(reply: Data((#"{"type":"system","subtype":"ui_invalidate"}"# + "\n" + #"{"type":"control_response","response":{"subtype":"success","request_id":"ulti-notch","response":"# + answer + "}}\n").utf8), now: Date(timeIntervalSince1970: 0))
        }
        let reset = Date(timeIntervalSince1970: 1_798_173_000)
        #expect(plan(#"{"subscription_type":"max","rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":37,"resets_at":"2026-12-25T04:30:00+00:00"},"seven_day":{"utilization":61.5,"resets_at":"2026-12-25T04:30:00.000000+00:00"},"seven_day_opus":null}}"#)
            == .limits(ClaudeUsage(session: .init(percent: 37, resetsAt: reset), week: .init(percent: 61.5, resetsAt: reset), updatedAt: Date(timeIntervalSince1970: 0))))
        // Nothing used since the last reset.
        #expect(plan(#"{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":0,"resets_at":null},"seven_day":null}}"#)
            == .limits(ClaudeUsage(session: .init(percent: 0, resetsAt: nil), week: nil, updatedAt: Date(timeIntervalSince1970: 0))))
        #expect(plan(#"{"subscription_type":null,"rate_limits_available":false,"rate_limits":null}"#) == .noLimits)
        #expect(plan(#"{"subscription_type":"max","rate_limits_available":true,"rate_limits":null}"#) == .noAnswer)
        #expect(ClaudePlan(reply: Data(#"{"type":"control_response","response":{"subtype":"error","error":"Unsupported control request subtype: get_usage"}}"#.utf8)) == .noAnswer)
        #expect(ClaudePlan(reply: nil) == .noAnswer)
        let quiet = ClaudeUsage(session: .init(percent: 0, resetsAt: nil), week: nil, updatedAt: Date())
        #expect(quiet.current() == quiet)
        let busy = ClaudeUsage(session: .init(percent: 4, resetsAt: reset), week: nil, updatedAt: Date())
        #expect(quiet.merged(with: busy).session?.percent == 4 && busy.merged(with: quiet).session?.percent == 0)
    }

    @Test func countsClaudeTokensOnce() throws {
        func line(_ id: String, _ time: String, output: Int, type: String = "assistant") -> Data {
            Data(#"{"type":"\#(type)","timestamp":"\#(time)","message":{"id":"\#(id)","usage":{"input_tokens":2,"cache_creation_input_tokens":30,"cache_read_input_tokens":500,"output_tokens":\#(output)}}}"#.utf8)
        }
        var count = AgentUsageLog()
        count.add(line: line("old", "2026-12-24T23:59:59.900Z", output: 1000), tool: .claude)
        // One answer in three parts, the first written before it was finished.
        for output in [1, 70, 70] { count.add(line: line("a", "2026-12-25T00:00:01.000Z", output: output), tool: .claude) }
        count.add(line: line("b", "2026-12-25T09:00:00Z", output: 5), tool: .claude)
        count.add(line: line("c", "2026-12-25T09:00:00.000Z", output: 9, type: "user"), tool: .claude)
        count.add(line: Data(#"{"type":"assistant","usage":"#.utf8), tool: .claude)
        let midnight = try Date("2026-12-25T00:00:00Z", strategy: .iso8601)
        #expect(count.total(since: midnight) == AgentTokens(input: 1064, output: 75, cached: 1000))
    }

    @Test func namesAndCostsClaudeConversations() throws {
        var log = AgentUsageLog()
        func add(_ line: String) { log.add(line: Data(line.utf8), tool: .claude) }
        add(#"{"type":"ai-title","aiTitle":"Fix the sign-in page","sessionId":"s1"}"#)
        add(#"{"type":"assistant","sessionId":"s1","cwd":"/x/my-app","timestamp":"2026-12-25T10:00:00.000Z","message":{"id":"a","usage":{"input_tokens":10,"output_tokens":3}}}"#)
        // A helper it started, in a file of its own.
        add(#"{"type":"assistant","sessionId":"s1","timestamp":"2026-12-25T10:05:00.000Z","message":{"id":"b","usage":{"input_tokens":20,"output_tokens":4}}}"#)
        add(#"{"type":"cost-state","sessionId":"s1","totalCostUSD":1.5}"#)
        add(#"{"type":"assistant","sessionId":"s2","cwd":"/x/site","timestamp":"2026-12-20T10:00:00.000Z","message":{"id":"c","usage":{"input_tokens":1,"output_tokens":1}}}"#)
        let start = try Date("2026-12-25T00:00:00Z", strategy: .iso8601)
        let first = try #require(log.conversations(since: start).first)
        #expect(log.conversations(since: start).count == 1 && log.conversations(since: .distantPast).map(\.id) == ["s1", "s2"])
        #expect(first.name == "Fix the sign-in page" && first.project == "my-app" && first.cost == 1.5 && first.tokens == AgentTokens(input: 30, output: 7))
        #expect(log.conversations(since: .distantPast).last?.name == nil && log.conversations(since: .distantPast).last?.cost == nil)
        // The user's own name wins, and the status line is ahead of the history.
        add(#"{"type":"custom-title","customTitle":"Sign-in","sessionId":"s1"}"#)
        log.add(statusLine: Data(#"{"session_id":"s1","session_name":"Something newer","cost":{"total_cost_usd":2.25}}"#.utf8))
        log.add(statusLine: Data(#"{"session_id":"s2","session_name":"Prices"}"#.utf8))
        #expect(log.names == ["s1": "Sign-in", "s2": "Prices"] && log.conversations(since: start).first?.cost == 2.25)
    }

    @Test func namesAndCostsCodexConversations() throws {
        var log = AgentUsageLog()
        func add(_ line: String, _ file: String = "one") { log.add(line: Data(line.utf8), tool: .codex, file: file) }
        func count(_ total: Int, _ input: Int, _ cached: Int, _ output: Int, at time: String) -> String {
            #"{"timestamp":"2026-12-25T\#(time).000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"output_tokens":\#(output)}},"rate_limits":null}}"#
        }
        add(#"{"timestamp":"2026-12-25T09:00:00.000Z","type":"session_meta","payload":{"session_id":"t1","id":"t1","cwd":"/x/site"}}"#)
        add(#"{"timestamp":"2026-12-25T09:00:00.000Z","type":"turn_context","payload":{"model":"gpt-6.2-sol"}}"#)
        add(#"{"timestamp":"2026-12-25T09:00:01.000Z","type":"event_msg","payload":{"type":"token_count","info":null}}"#)
        let one = count(1_100_000, 1_000_000, 0, 100_000, at: "09:01:00")
        let two = count(1_300_000, 200_000, 100_000, 0, at: "09:02:00")
        // Said again when the limits change.
        for line in [one, two, two] { add(line) }
        add(#"{"id":"t1","thread_name":"Landing page","updated_at":"2026-12-25T09:00:00Z"}"#, "index")
        add(#"{"id":"t1","thread_name":"New landing page","updated_at":"2026-12-25T09:03:00Z"}"#, "index")
        let found = try #require(log.conversations(since: .distantPast).first)
        #expect(found.name == "New landing page" && found.project == "site" && found.tokens == AgentTokens(input: 1_200_000, output: 100_000, cached: 100_000))
        // The first is long: 1M × $2 × 2 + 0.1M × $10 × 1.5. The second: 0.1M × $2 + 0.1M × $0.10.
        #expect(abs((found.cost ?? 0) - 5.71) < 0.0001)
        // A copy of the conversation repeats what was used before it, then goes on with a model without a price.
        add(#"{"timestamp":"2026-12-25T10:00:00.000Z","type":"session_meta","payload":{"session_id":"t2","id":"t2","forked_from_id":"t1","cwd":"/x/site"}}"#, "two")
        add(#"{"timestamp":"2026-12-25T10:00:00.000Z","type":"session_meta","payload":{"session_id":"t1","id":"t1","cwd":"/x/site"}}"#, "two")
        add(count(1_100_000, 1_000_000, 0, 100_000, at: "10:00:00"), "two")
        add(#"{"timestamp":"2026-12-25T10:00:00.000Z","type":"turn_context","payload":{"model":"gpt-unheard-of"}}"#, "two")
        add(count(1_300_010, 5, 0, 5, at: "10:01:00"), "two")
        let copy = try #require(log.conversations(since: .distantPast).first)
        #expect(copy.id == "t2" && copy.tokens == AgentTokens(input: 5, output: 5) && copy.cost == nil && copy.name == nil)
        #expect(log.copiedFrom == ["t1"])
        // Another conversation that happens to use the same numbers is another conversation.
        add(#"{"timestamp":"2026-12-25T11:00:00.000Z","type":"session_meta","payload":{"session_id":"t3","id":"t3","cwd":"/x/site"}}"#, "three")
        add(count(1_300_010, 5, 0, 5, at: "11:01:00"), "three")
        #expect(log.conversations(since: .distantPast).map(\.id) == ["t3", "t2", "t1"])
        #expect(log.total(since: .distantPast).output == 100_010 && log.total(of: [.claude], since: .distantPast) == AgentTokens())
    }

    @Test func readsCodexLimits() {
        var log = AgentUsageLog()
        func add(_ limits: String, at time: String, info: String = "") {
            log.add(line: Data(#"{"timestamp":"2026-12-25T\#(time):00.000Z","type":"event_msg","payload":{"type":"token_count"\#(info),"rate_limits":\#(limits)}}"#.utf8), tool: .codex, file: "one")
        }
        func window(_ used: String, _ minutes: Int, _ reset: Int) -> String { #"{"used_percent":\#(used),"window_minutes":\#(minutes),"resets_at":\#(reset)}"# }
        add("null", at: "09:00", info: #","info":null"#)
        add(#"{"limit_id":"codex","primary":null,"secondary":null,"credits":null}"#, at: "09:00")
        #expect(log.codexLimits == nil)
        // A window that leaves something out isn't guessed at.
        add(#"{"primary":{"used_percent":5.0,"window_minutes":null,"resets_at":10000}}"#, at: "09:00")
        #expect(log.codexLimits == nil)
        // Both windows, without `info` and before anything says whose file it is.
        add(#"{"limit_id":"codex","primary":\#(window("23.5", 299, 10_000)),"secondary":\#(window("104.0", 10_080, 900_000))}"#, at: "10:00")
        #expect(log.codexLimits?.session == .init(percent: 23.5, resetsAt: Date(timeIntervalSince1970: 10_000), name: "5 hours"))
        #expect(log.codexLimits?.week == .init(percent: 100, resetsAt: Date(timeIntervalSince1970: 900_000), name: "Week"))
        #expect(log.codexLimits?.current(at: Date(timeIntervalSince1970: 20_000))?.session == nil && log.codexLimits?.current(at: Date(timeIntervalSince1970: 20_000))?.week != nil)
        #expect(log.codexLimits?.current(at: Date(timeIntervalSince1970: 1_000_000)) == nil)
        // An older line read later, and one model's own limit.
        add(#"{"primary":\#(window("2", 300, 10_000))}"#, at: "08:00")
        add(#"{"limit_id":"codex_other","primary":\#(window("90", 300, 10_000))}"#, at: "11:00")
        #expect(log.codexLimits?.session?.percent == 23.5)
        // A plan with a week only, from a version that names no limit.
        add(#"{"primary":\#(window("30", 10_080, 900_000)),"secondary":null}"#, at: "12:00", info: #","info":null"#)
        #expect(log.codexLimits?.session?.name == "Week" && log.codexLimits?.session?.percent == 30 && log.codexLimits?.week == nil)
        #expect([15, 60, 90, 1441, 4320].map { ClaudeUsage.name(minutes: $0) } == ["15 minutes", "1 hour", "90 minutes", "1 day", "3 days"])
        #expect(log.total(since: .distantPast) == AgentTokens())
    }

    private let noon = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_798_200_000)).addingTimeInterval(12 * 3600)

    /// Percentages, with the resets in seconds from noon.
    private func used(_ session: Double, _ sessionReset: Double = 7200, week: Double = 10, _ weekReset: Double = 200_000) -> ClaudeUsage {
        ClaudeUsage(session: .init(percent: session, resetsAt: noon.addingTimeInterval(sessionReset)), week: .init(percent: week, resetsAt: noon.addingTimeInterval(weekReset)), updatedAt: noon)
    }

    @Test func warnsOncePerLevelAndReset() {
        var warnings = LimitWarnings()
        #expect(warnings.check([.claude: used(79)], level: 80, now: noon) == nil && warnings.said.isEmpty)
        #expect(warnings.check([.claude: used(99)], level: 0, now: noon) == nil && warnings.said.isEmpty)
        #expect(warnings.check([.claude: used(81)], level: 80, now: noon)?.percent == 81)
        #expect(warnings.check([.claude: used(85)], level: 80, now: noon) == nil)
        // The reset's time wobbles, both ways.
        #expect(warnings.check([.claude: used(86, 7200 + 290)], level: 80, now: noon) == nil)
        #expect(warnings.check([.claude: used(86, 7200 - 290)], level: 80, now: noon) == nil)
        // A lower level was passed on the way.
        #expect(warnings.check([.claude: used(86)], level: 75, now: noon) == nil)
        // The other tool has its own.
        #expect(warnings.check([.claude: used(86), .codex: used(82)], level: 80, now: noon)?.tool == .codex)
        #expect(warnings.check([.claude: used(100)], level: 80, now: noon)?.isUsedUp == true)
        #expect(warnings.check([.claude: used(100)], level: 80, now: noon) == nil)
        // Just after the reset, a late report of the old window isn't news.
        #expect(warnings.check([.claude: used(100, 7200 + 200)], level: 80, now: noon.addingTimeInterval(7300)) == nil)
        // The next five hours.
        let later = noon.addingTimeInterval(20_000)
        #expect(warnings.check([.claude: used(81, 25_000)], level: 80, now: later)?.percent == 81)
        #expect(warnings.said.count == 1)
    }

    @Test func warnsOfTheMostUsedLimit() {
        var warnings = LimitWarnings()
        #expect(warnings.check([.claude: used(82, week: 91), .codex: used(85)], level: 80, now: noon)?.window == "Week")
        #expect(warnings.said.count == 3)
        #expect(warnings.check([.claude: used(83, week: 92), .codex: used(86)], level: 80, now: noon) == nil)
        // Straight to the limit is said once, and of two the later reset.
        var other = LimitWarnings()
        #expect(other.check([.claude: used(100, week: 100)], level: 80, now: noon)?.window == "Week")
        #expect(other.check([.claude: used(100, week: 100)], level: 80, now: noon) == nil)
    }

    @Test func limitWarningsAreRememberedAfterARelaunch() throws {
        var warnings = LimitWarnings()
        #expect(warnings.check([.claude: used(81)], level: 80, now: noon) != nil)
        var relaunched = try JSONDecoder().decode(LimitWarnings.self, from: JSONEncoder().encode(warnings))
        #expect(relaunched.check([.claude: used(84)], level: 80, now: noon) == nil)
    }

    @Test func oldLimitsAreNotWarnedAbout() {
        var warnings = LimitWarnings()
        // Codex's history from before its last reset. Its week is still going.
        #expect(warnings.check([.codex: used(95, -60)], level: 80, now: noon) == nil)
        #expect(warnings.check([.codex: used(95, -60, week: 88)], level: 80, now: noon)?.window == "Week")
        // Nothing used since the reset, so there's no time for it.
        #expect(warnings.check([.claude: ClaudeUsage(session: .init(percent: 0, resetsAt: nil), week: nil, updatedAt: noon)], level: 80, now: noon) == nil)
    }

    @Test func limitWarningsSayWhenItResets() {
        func text(_ tool: AgentTool, _ window: String, _ percent: Double, _ seconds: Double) -> String {
            LimitWarning(tool: tool, window: window, percent: percent, resetsAt: noon.addingTimeInterval(seconds)).text(now: noon)
        }
        let soon = noon.addingTimeInterval(13_200), far = noon.addingTimeInterval(2 * 86_400)
        let time = soon.formatted(date: .omitted, time: .shortened)
        let day = "\(far.formatted(.dateTime.weekday(.abbreviated))) \(far.formatted(date: .omitted, time: .shortened))"
        #expect(text(.claude, "5 hours", 80.2, 13_200) == "Claude: 80% of 5 hours used, resets \(time)")
        #expect(text(.claude, "5 hours", 99.7, 13_200) == "Claude: 99% of 5 hours used, resets \(time)")
        #expect(text(.claude, "5 hours", 100, 13_200) == "Claude: 5-hour limit reached, resets \(time)")
        #expect(text(.codex, "Week", 91, 2 * 86_400) == "Codex: 91% used this week, resets \(day)")
        #expect(text(.codex, "Week", 100, 2 * 86_400) == "Codex: weekly limit reached, resets \(day)")
    }

    @Test func requestArrivesInPieces() {
        let whole = Data("POST /claude HTTP/1.1\r\nHost: x\r\nX-App: com.apple.Terminal\r\nContent-Length: 5\r\n\r\nhello".utf8)
        for n in 0..<whole.count { #expect(HookRequest(whole.prefix(n)) == nil) }
        let request = HookRequest(whole)
        #expect(request?.path == "/claude" && request?.app == "com.apple.Terminal" && request?.body == Data("hello".utf8))
    }

    @Test func paletteFindsThings() {
        #expect(paletteRank("", title: "Anything", keywords: []) == 0)
        #expect(paletteRank("st foc", title: "Start 25-minute focus", keywords: []) != nil)
        #expect(paletteRank("pomo", title: "Start 25-minute focus", keywords: ["pomodoro"]) == 10)
        #expect(paletteRank("xyz", title: "Start", keywords: ["go"]) == nil)
        let title = paletteRank("clip", title: "Clipboard", keywords: []) ?? 99
        #expect(title < paletteRank("clip", title: "Open Clipboard", keywords: []) ?? 0)
    }

    @Test func jsonKeepsOrderAndNumbers() {
        #expect(tidyJSON(#"{"b":1.0,"a":[1,{"x":"a, {b}\" :"}],"e":{},"f":[]}"#) == """
        {
          "b": 1.0,
          "a": [
            1,
            {
              "x": "a, {b}\\" :"
            }
          ],
          "e": {},
          "f": []
        }
        """)
        #expect(tidyJSON("{oops}") == nil && tidyJSON("hello") == nil)
    }

    @Test func serversTheUserStarted() {
        let listening = "p10\ncnode\nf20\nn*:3000\nf21\nn[::1]:3000\np11\ncControlCenter\nf9\nn*:5000\np12\ncpython3\nf3\nn127.0.0.1:8000\n"
        let folders = "p10\ncnode\nfcwd\nn/Users/me/my-app\np11\ncControlCenter\nfcwd\nn/\np12\ncpython3\nfcwd\nn/Users/me/api\n"
        #expect(LocalServer.list(listening: listening, folders: folders).map { "\($0.port) \($0.command) \($0.project)" } == ["3000 node my-app", "8000 python3 api"])
    }

    @Test func shortcutLabels() {
        #expect(Shortcut(49, [.option], "Space").label == "⌥Space")
        #expect(Shortcut(9, [.command, .control, .option], "V").label == "⌃⌥⌘V")
        #expect(!Shortcut(9, [.shift], "V").isUsable)
    }
}
