import Foundation
import NotchCore

/// Reads the numbers and names in what Claude Code and Codex write down. The terminal, the
/// editors and the tools' own Mac apps all write to the same folders.
public actor AgentHistory {
    public struct Report: Equatable, Sendable {
        /// Nil when there is no history on this Mac.
        public var today: AgentTokens?
        public var conversations: [AgentConversation]
        public var names: [String: String]
        public var codexLimits: ClaudeUsage?
    }

    private let home: URL
    private var log = AgentUsageLog()
    /// How far each file has been read.
    private var read: [URL: UInt64] = [:]

    public init(home: URL = .homeDirectory) { self.home = home }

    /// Today's tokens, and the conversations used since `start`.
    public func report(on tools: [AgentTool] = AgentTool.allCases, today: Date, since start: Date) -> Report {
        var hasHistory = false
        for tool in tools {
            let folder = home.appending(path: tool == .claude ? ".claude/projects" : ".codex/sessions").resolvingSymlinksInPath()
            if tool == .codex { readOn(home.appending(path: ".codex/session_index.jsonl").resolvingSymlinksInPath(), tool) }
            guard FileManager.default.fileExists(atPath: folder.path),
                  let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(Self.keys)) else { continue }
            hasHistory = true
            let all = files.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" }
            // Codex's limits are in there too, and its week's can be a week old.
            let oldest = min(start, tool == .codex ? today.addingTimeInterval(-7 * 86_400) : today)
            let changed = all.filter { (try? $0.resourceValues(forKeys: Self.keys).contentModificationDate) ?? .distantPast >= oldest }
            if tool == .claude {
                // A conversation used today can have helpers that finished last month.
                let used = Set(changed.map(Self.conversation))
                for file in all where used.contains(Self.conversation(file)) { readOn(file, tool) }
            } else {
                // ponytail: an old Codex helper isn't found this way, its name doesn't say whose it was.
                for file in changed { readOn(file, tool) }
                // What a copy repeats belongs to the original, however old, and that can be a copy too.
                var known: Set<String> = []
                while case let new = log.copiedFrom.subtracting(known), !new.isEmpty {
                    known.formUnion(new)
                    for file in all where new.contains(where: { file.lastPathComponent.contains($0) }) { readOn(file, tool) }
                }
            }
        }
        return Report(today: hasHistory ? log.total(of: tools, since: today) : nil, conversations: log.conversations(of: tools, since: start), names: log.names,
                      codexLimits: tools.contains(.codex) ? log.codexLimits : nil)
    }

    public func hear(statusLine: Data) { log.add(statusLine: statusLine) }

    private static let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]

    /// Claude Code keeps `<id>.jsonl`, and what its helpers wrote in the folder `<id>` beside it.
    private static func conversation(_ file: URL) -> String {
        let parts = file.path.components(separatedBy: "/subagents/")
        return parts.count > 1 ? parts[0] : file.deletingPathExtension().path
    }

    private func readOn(_ file: URL, _ tool: AgentTool) {
        guard let size = (try? file.resourceValues(forKeys: Self.keys))?.fileSize.map({ UInt64($0) }) else { return }
        // Shorter than before: rewritten, so start over. Ids keep it from counting twice.
        let done = read[file].flatMap { $0 <= size ? $0 : nil } ?? 0
        if done < size { read[file] = done + add(file, tool, from: done) }
    }

    /// Returns how much was used: up to the last whole line, the rest is still being written.
    // ponytail: a long conversation is read from its start the first time, about a tenth of a
    // second for 70 MB. Read backwards from the end if that ever shows.
    private func add(_ file: URL, _ tool: AgentTool, from start: UInt64) -> UInt64 {
        guard let handle = try? FileHandle(forReadingFrom: file), (try? handle.seek(toOffset: start)) != nil else { return 0 }
        defer { try? handle.close() }
        var used: UInt64 = 0
        var rest = Data()
        while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            autoreleasepool {
                rest.append(chunk)
                guard let end = rest.lastIndex(of: 0x0A) else { return }
                for line in rest[...end].split(separator: 0x0A) { log.add(line: Data(line), tool: tool, file: file.path) }
                used += UInt64(end - rest.startIndex + 1)
                rest = Data(rest[(end + 1)...])
            }
        }
        return used
    }
}
