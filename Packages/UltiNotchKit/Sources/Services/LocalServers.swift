import Foundation
import NotchCore

/// Dev servers running on this Mac. Looked up when asked, never watched.
public enum LocalServers {
    public static func list() async -> [LocalServer] {
        let listening = await run("/usr/sbin/lsof", ["-nP", "-a", "-u", "\(getuid())", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"])
        let pids = Set(listening.split(separator: "\n").filter { $0.hasPrefix("p") }.map { $0.dropFirst() })
        guard !pids.isEmpty else { return [] }
        let folders = await run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", pids.joined(separator: ","), "-F", "pcn"])
        return LocalServer.list(listening: listening, folders: folders)
    }

    /// Asks it to quit, as Control-C would. Checks first that the number still belongs to the
    /// same server, since macOS reuses them.
    public static func stop(_ server: LocalServer) async {
        guard await list().contains(server) else { return }
        kill(server.pid, SIGTERM)
    }

    private static func run(_ tool: String, _ arguments: [String]) async -> String {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return "" }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}
