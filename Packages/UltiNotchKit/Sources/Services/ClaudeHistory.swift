import Foundation
import NotchCore

/// Reads the numbers in Claude Code's history. The terminal, VS Code and the Claude app's own
/// coding sessions all write to the same folder.
public actor ClaudeHistory {
    private let folder: URL
    private var count = ClaudeTokenCount()
    /// How far each file has been read.
    private var read: [URL: UInt64] = [:]

    public init(home: URL = .homeDirectory) { folder = home.appending(path: ".claude/projects").resolvingSymlinksInPath() }

    /// Nil when there is no history on this Mac.
    public func tokens(since start: Date) -> ClaudeTokens? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard FileManager.default.fileExists(atPath: folder.path),
              let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return nil }
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let values = try? file.resourceValues(forKeys: keys), let size = values.fileSize,
                  let changed = values.contentModificationDate, changed >= start else { continue }
            // Shorter than before: rewritten, so start over. Ids keep it from counting twice.
            let done = read[file].flatMap { $0 <= size ? $0 : nil } ?? 0
            if done < size { read[file] = done + add(file, from: done) }
        }
        return count.total(since: start)
    }

    /// Returns how much was used: up to the last whole line, the rest is still being written.
    // ponytail: a long conversation is read from its start the first time, about a tenth of a
    // second for 70 MB. Read backwards from the end if that ever shows.
    private func add(_ file: URL, from start: UInt64) -> UInt64 {
        guard let handle = try? FileHandle(forReadingFrom: file), (try? handle.seek(toOffset: start)) != nil else { return 0 }
        defer { try? handle.close() }
        var used: UInt64 = 0
        var rest = Data()
        while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            autoreleasepool {
                rest.append(chunk)
                guard let end = rest.lastIndex(of: 0x0A) else { return }
                for line in rest[...end].split(separator: 0x0A) { count.add(line: Data(line)) }
                used += UInt64(end - rest.startIndex + 1)
                rest = Data(rest[(end + 1)...])
            }
        }
        return used
    }
}
