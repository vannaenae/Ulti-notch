import Foundation
import NotchCore
import Testing
@testable import Services

/// Runs the very commands the app writes into a tool's settings, against the real listener.
@Suite("Coding tools", .serialized)
@MainActor
struct AgentServiceTests {
    private let home = URL(fileURLWithPath: "/tmp/un-\(UUID().uuidString.prefix(8))/it's home")

    private func command(for event: String, in settings: Data) throws -> String {
        let root = try #require(JSONSerialization.jsonObject(with: settings) as? [String: Any])
        let groups = try #require((root["hooks"] as? [String: Any])?[event] as? [[String: Any]])
        return try #require((groups.last?["hooks"] as? [[String: Any]])?.first?["command"] as? String)
    }

    private nonisolated func run(_ command: String, _ input: String) async -> (String, Int32) {
        await Task.detached {
            let process = Process(), out = Pipe(), stdin = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            process.environment = ["__CFBundleIdentifier": "com.example.terminal"]
            process.standardOutput = out
            process.standardInput = stdin
            try? process.run()
            try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (String(decoding: data, as: UTF8.self), process.terminationStatus)
        }.value
    }

    private func json(_ event: String, padding: Int = 0) -> String {
        #"{"session_id":"s","hook_event_name":"\#(event)","cwd":"/x/my-app","tool_name":"Bash","tool_input":{"command":"ls"},"extra":"\#(String(repeating: "a", count: padding))"}"#
    }

    @Test func connectAskAnswerDisconnect() async throws {
        try FileManager.default.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let file = home.appending(path: ".claude/settings.json")
        try Data(#"{"model":"opus"}"#.utf8).write(to: file)
        let service = AgentService(folder: home.appending(path: "s"), home: home)
        #expect(service.isInstalled(.claude) && !service.isInstalled(.codex) && !service.isConnected(.claude))
        try service.setConnected(true, .claude)
        #expect(service.isConnected(.claude))
        let settings = try Data(contentsOf: file)
        let ask = try command(for: "PermissionRequest", in: settings), stop = try command(for: "Stop", in: settings)

        // App not running: silent, quick, and never an error.
        #expect(await run(ask, json("PermissionRequest")) == ("", 0))

        var heard: [AgentEvent] = []
        var answer = AgentAnswer.allow
        service.messages.subscribe { message in
            guard case .event(let event, let request) = message else { return }
            heard.append(event)
            if let request { service.answer(request, answer) }
        }
        service.start()
        try await Task.sleep(for: .milliseconds(300))
        #expect(await run(ask, json("PermissionRequest")) == (AgentAnswer.allow.reply, 0))
        answer = .deny
        #expect(await run(ask, json("PermissionRequest")) == (AgentAnswer.deny.reply, 0))
        // A question, answered with its second choice.
        let question = #"{"session_id":"s","hook_event_name":"PermissionRequest","cwd":"/x/my-app","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which colour?","header":"Colour","options":[{"label":"Red","description":"Warm"},{"label":"It's blue 💙","description":"Cool"}],"multiSelect":false}]}}"#
        let questions = try #require(AgentEvent(tool: .claude, app: nil, json: Data(question.utf8))?.questions)
        let blue = AgentAnswer.choices(questions, [[1]])
        answer = blue
        #expect(await run(ask, question) == (blue.reply, 0))
        #expect(blue.reply.contains(#""answers":{"Which colour?":"It's blue 💙"}"#))
        #expect(await run(stop, json("Stop", padding: 3_000_000)) == ("", 0))
        #expect(heard.map(\.name) == ["PermissionRequest", "PermissionRequest", "PermissionRequest", "Stop"])
        #expect(heard.first?.app == "com.example.terminal" && heard.first?.detail == "ls")
        service.stop()

        try service.setConnected(false, .claude)
        #expect(!service.isConnected(.claude))
        #expect(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String] == ["model": "opus"])
        #expect(try Data(contentsOf: file.appendingPathExtension("before-ulti-notch")) == Data(#"{"model":"opus"}"#.utf8))
    }

    @Test func backupIsTheFirstFileAndStaysPrivate() throws {
        try FileManager.default.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let file = home.appending(path: ".claude/settings.json"), backup = file.appendingPathExtension("before-ulti-notch")
        let original = Data(#"{"theme":"dark"}"#.utf8)
        try original.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let service = AgentService(folder: home.appending(path: "s"), home: home)
        try service.setConnected(true, .claude)
        #expect(try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int == 0o600)
        try service.setConnected(false, .claude)
        try Data(#"{"theme":"light"}"#.utf8).write(to: file)
        try service.setConnected(true, .claude)
        #expect(try Data(contentsOf: backup) == original)
    }

    @Test func usageArrivesAndTheirStatusLineStillShows() async throws {
        try FileManager.default.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let file = home.appending(path: ".claude/settings.json")
        try Data(#"{"statusLine":{"type":"command","command":"grep -o five_hour"}}"#.utf8).write(to: file)
        let service = AgentService(folder: home.appending(path: "s"), home: home)
        try service.setConnected(true, .claude)
        #expect(AgentHooks.reportsUsage(in: try Data(contentsOf: file)))
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let line = try #require((root["statusLine"] as? [String: Any])?["command"] as? String)
        let input = #"{"session_id":"s","rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1738425600}}}"#
        // Theirs works whether or not the app is running.
        #expect(await run(line, input) == ("five_hour\n", 0))
        var heard: ClaudeUsage?
        service.messages.subscribe { if case .usage(let usage) = $0 { heard = usage } }
        service.start()
        defer { service.stop() }
        try await Task.sleep(for: .milliseconds(300))
        #expect(await run(line, input) == ("five_hour\n", 0))
        #expect(heard?.session?.percent == 23.5 && heard?.week == nil)
    }

    @Test func noticesWhenTheToolStopsWaiting() async throws {
        try FileManager.default.createDirectory(at: home.appending(path: ".codex"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let service = AgentService(folder: home.appending(path: "s"), home: home)
        try service.setConnected(true, .codex)
        let ask = try command(for: "PermissionRequest", in: Data(contentsOf: home.appending(path: ".codex/hooks.json")))
        var asked: UUID?, hungUp: UUID?
        service.messages.subscribe {
            switch $0 {
            case .event(_, let request): asked = request
            case .hungUp(let request): hungUp = request
            case .usage: break
            }
        }
        service.start()
        defer { service.stop() }
        try await Task.sleep(for: .milliseconds(300))
        _ = await run(ask.replacingOccurrences(of: "-m 60", with: "-m 1"), json("PermissionRequest"))
        try await Task.sleep(for: .milliseconds(300))
        #expect(asked != nil && asked == hungUp)
    }

    @Test func findsARealServer() async throws {
        let folder = home.appending(path: "my-site")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        process.arguments = ["-l", "127.0.0.1", "48213"]
        process.currentDirectoryURL = folder
        try process.run()
        defer { process.terminate() }
        try await Task.sleep(for: .milliseconds(500))
        let server = try #require(await LocalServers.list().first { $0.port == 48213 })
        #expect(server.project == "my-site" && server.command == "nc")
        await LocalServers.stop(server)
        process.waitUntilExit()
        #expect(process.terminationReason == .uncaughtSignal)
    }

    /// A stand-in program: it checks what it's asked and answers like the real one.
    @Test func asksEachCopyOfClaudeCode() async throws {
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let claude = ClaudeProgram(home: home)
        func install(_ path: String, _ script: String) throws {
            let file = home.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\n\(script)\n".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        func reply(_ answer: String) -> String { #"read line; case "$line" in *get_usage*) echo '{"type":"control_response","response":{"response":\#(answer)}}';; esac"# }
        try install(".local/bin/claude", "exit 1")
        // Anything else installed on this Mac comes after these, and it isn't signed in.
        #expect(claude.copies().first?.path == home.appending(path: ".local/bin/claude").path && claude.isInstalled)
        try install(".vscode/extensions/anthropic.claude-code-2.1.99/resources/native-binary/claude", "exit 1")
        try install(".vscode/extensions/anthropic.claude-code-2.1.358/resources/native-binary/claude", reply(#"{"rate_limits_available":false}"#))
        #expect(await claude.plan() == .noLimits)
        try install("Library/Application Support/Claude/claude-code/2.1.358/build/claude.app/Contents/MacOS/claude", "[ -z \"$ANTHROPIC_API_KEY\" ] && [ \"$HOME\" = \"\(home.path)\" ] && " + reply(#"{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":7,"resets_at":null}}}"#))
        guard case .limits(let usage) = await claude.plan() else { Issue.record("No limits"); return }
        #expect(usage.session?.percent == 7)
        #expect(claude.copies().filter { $0.path.contains(".vscode") }.first?.path.contains("2.1.358") == true)
        // Quoted, as this folder has a space and an apostrophe in it.
        try install(".local/bin/claude", "echo \"$1 $2\"")
        let command = try #require(claude.signInCommand)
        #expect(await run(command, "") == ("auth login\n", 0))
    }

    @Test func readsHistoryAsItGrows() async throws {
        let folder = home.appending(path: ".claude/projects/app/s/subagents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        #expect(await AgentHistory(home: home.appending(path: "nobody")).report(today: .distantPast, since: .distantPast).today == nil)
        let start = Date().addingTimeInterval(-60)
        func line(_ id: String) -> String {
            #"{"type":"assistant","timestamp":"\#(Date().ISO8601Format())","message":{"id":"\#(id)","usage":{"input_tokens":10,"output_tokens":3}}}"# + "\n"
        }
        let file = folder.appending(path: "agent-1.jsonl")
        try Data((line("a") + line("a") + String(line("b").dropLast(20))).utf8).write(to: file)
        let history = AgentHistory(home: home)
        #expect(await history.report(today: start, since: start).today == AgentTokens(input: 10, output: 3))
        // The rest of the line, and another conversation.
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line("b").suffix(20).utf8))
        try handle.close()
        try Data(line("c").utf8).write(to: folder.appending(path: "agent-2.jsonl"))
        #expect(await history.report(today: start, since: start).today == AgentTokens(input: 30, output: 9))
        // Rewritten, shorter.
        try Data(line("a").utf8).write(to: file)
        #expect(await history.report(today: start, since: start).today == AgentTokens(input: 30, output: 9))
        // Codex keeps its own folder, and names in one file.
        let codex = home.appending(path: ".codex/sessions/2026/12/27")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        try Data(#"{"id":"t","thread_name":"Landing page"}"#.appending("\n").utf8).write(to: home.appending(path: ".codex/session_index.jsonl"))
        let now = Date().ISO8601Format()
        try Data("""
        {"timestamp":"\(now)","type":"session_meta","payload":{"id":"t","cwd":"/x/site"}}
        {"timestamp":"\(now)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":3},"last_token_usage":{"input_tokens":2,"output_tokens":1}},"rate_limits":{"limit_id":"codex","primary":{"used_percent":12.0,"window_minutes":300,"resets_at":1798173000}}}}

        """.utf8).write(to: codex.appending(path: "rollout-1.jsonl"))
        let report = await history.report(today: start, since: start)
        #expect(report.today == AgentTokens(input: 32, output: 10) && report.conversations.map(\.name) == ["Landing page"] && report.names == ["t": "Landing page"])
        #expect(report.codexLimits?.session?.percent == 12)
        let claudeOnly = await history.report(on: [.claude], today: start, since: start)
        #expect(claudeOnly.conversations.isEmpty && claudeOnly.codexLimits == nil)
        // Used today, copied from one used long ago, and with a helper that finished long ago.
        let old = Date().addingTimeInterval(-90 * 86_400)
        func write(_ text: String, _ path: String, _ date: Date) throws {
            let file = home.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        }
        func said(_ id: String, _ date: Date) -> String {
            #"{"type":"assistant","sessionId":"long","timestamp":"\#(date.ISO8601Format())","message":{"id":"\#(id)","usage":{"input_tokens":10,"output_tokens":3}}}"# + "\n"
        }
        try write(said("x", Date()), ".claude/projects/app/long.jsonl", Date())
        try write(said("y", old), ".claude/projects/app/long/subagents/agent-1.jsonl", old)
        try write(said("z", old), ".claude/projects/app/other.jsonl", old)
        func meta(_ id: String, _ more: String = "") -> String { #"{"timestamp":"\#(now)","type":"session_meta","payload":{"id":"\#(id)"\#(more)}}"# + "\n" }
        func used(_ total: Int, _ date: Date) -> String {
            #"{"timestamp":"\#(date.ISO8601Format())","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"input_tokens":100,"output_tokens":50}}}}"# + "\n"
        }
        try write(meta("first") + used(150, old), ".codex/sessions/2026/09/rollout-1-first.jsonl", old)
        try write(meta("copy", #","forked_from_id":"first""#) + meta("first") + used(150, Date()) + used(300, Date()), ".codex/sessions/2026/12/rollout-2-copy.jsonl", Date())
        let later = await AgentHistory(home: home).report(today: start, since: start).conversations
        #expect(later.first { $0.id == "long" }?.tokens == AgentTokens(input: 20, output: 6))
        #expect(later.first { $0.id == "copy" }?.tokens == AgentTokens(input: 100, output: 50) && !later.contains { $0.id == "first" })
        #expect(await history.report(today: Date().addingTimeInterval(60), since: start).today == AgentTokens())
        // Codex was last used three days ago, and only today's conversations are asked for.
        let earlier = Date().addingTimeInterval(-3 * 86_400)
        try write(#"{"timestamp":"\#(earlier.ISO8601Format())","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"secondary":{"used_percent":40.0,"window_minutes":10080,"resets_at":1798173000}}}}"# + "\n",
                  "rested/.codex/sessions/2026/rollout-1.jsonl", earlier)
        let rested = await AgentHistory(home: home.appending(path: "rested")).report(today: start, since: start)
        #expect(rested.codexLimits?.week?.percent == 40 && rested.conversations.isEmpty)
    }
}
