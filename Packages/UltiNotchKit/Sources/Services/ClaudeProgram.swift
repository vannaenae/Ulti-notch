import Foundation
import NotchCore

/// The user's own copies of Claude Code. It knows the plan's limits, so UltiNotch asks it, the way
/// Anthropic's own tools do, and never sees a password or token.
public struct ClaudeProgram: Sendable {
    private let home: URL
    public init(home: URL = .homeDirectory) { self.home = home }

    /// The terminal's first, then the ones inside VS Code and the Claude app. All share one login.
    func copies() -> [URL] {
        let fixed = ["\(home.path)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home.path)/.claude/local/claude",
                     "\(home.path)/.volta/bin/claude", "\(home.path)/.bun/bin/claude", "\(home.path)/.local/share/fnm/aliases/default/bin/claude"]
            .map { URL(fileURLWithPath: $0) }
        /// Newest version first.
        func inside(_ folder: String, _ path: (String) -> String?) -> [URL] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: home.appending(path: folder).path)) ?? []
            return names.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.compactMap(path).map { home.appending(path: "\(folder)/\($0)") }
        }
        let extensions = [".vscode", ".vscode-insiders", ".cursor", ".windsurf"].flatMap { editor in
            inside("\(editor)/extensions") { $0.hasPrefix("anthropic.claude-code-") ? "\($0)/resources/native-binary/claude" : nil }
        }
        // The app's folders have moved between versions, so look a few levels down.
        let app = inside("Library/Application Support/Claude/claude-code") { $0 }.compactMap { version -> URL? in
            guard let files = FileManager.default.enumerator(at: version, includingPropertiesForKeys: nil) else { return nil }
            for case let file as URL in files {
                if files.level > 5 { files.skipDescendants() }
                if file.lastPathComponent == "claude", Self.isProgram(file) { return file }
            }
            return nil
        }
        return (fixed + inside(".nvm/versions/node") { "\($0)/bin/claude" } + extensions + app).filter(Self.isProgram)
    }

    private static func isProgram(_ file: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: file.path)
    }

    public var isInstalled: Bool { !copies().isEmpty }

    /// Asks each copy until one knows. No message is sent to Claude, so it uses nothing of the plan.
    public func plan() async -> ClaudePlan {
        var best = ClaudePlan.noProgram
        for copy in copies() {
            let answer = ClaudePlan(reply: await run(copy))
            if case .limits = answer { return answer }
            if best == .noProgram || answer == .noLimits { best = answer }
        }
        return best
    }

    /// For the user to run in Terminal. Signing in is between them and Claude Code.
    public var signInCommand: String? {
        copies().first.map { "'\($0.path.replacingOccurrences(of: "'", with: #"'\''"#))' auth login" }
    }

    /// Whether every copy on this Mac knows the hooks about failures. One older copy might refuse the whole settings file.
    public func tellsFailures() async -> Bool {
        let all = copies()
        for copy in all {
            let version = await run(copy, ["--version"], input: "", seconds: 10).map { String(decoding: $0, as: UTF8.self) }
            guard let version, AgentTool.tellsFailures(version: version) else { return false }
        }
        return !all.isEmpty
    }

    /// What it printed, nil if it failed. Left to finish even when nobody waits any more: it may be
    /// renewing the user's login, and stopping it halfway would sign them out.
    private func run(_ program: URL, _ arguments: [String] = ClaudePlan.arguments, input question: String = ClaudePlan.question, seconds: Double = 60) async -> Data? {
        let process = Process(), output = Pipe(), input = Pipe()
        process.executableURL = program
        process.arguments = arguments
        // An empty folder of ours, so it never looks through the user's files.
        let folder = URL.applicationSupportDirectory.appending(path: "Ulti Notch/claude")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        process.currentDirectoryURL = folder
        // Nothing else from our surroundings: a leftover key would be used instead of the login.
        process.environment = ["HOME": home.path, "USER": NSUserName(), "LOGNAME": NSUserName(), "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8",
                               "PATH": "\(program.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                               "DISABLE_AUTOUPDATER": "1"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = input
        signal(SIGPIPE, SIG_IGN)
        guard (try? process.run()) != nil else { return nil }
        try? input.fileHandleForWriting.write(contentsOf: Data(question.utf8))
        try? input.fileHandleForWriting.close()
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                let limit = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: limit)
                let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                process.waitUntilExit()
                limit.cancel()
                done.resume(returning: process.terminationStatus == 0 ? data : nil)
            }
        }
    }
}
