import AppKit
import NotchCore

/// System-wide Now Playing: any app that shows up in Control Center, browsers included.
///
/// Main source is the media bridge (Bridge/UltiMedia.m), a child process that needs no
/// permission. If it can't start or macOS stops answering it, Music and Spotify still work
/// through their public notifications, with AppleScript controls.
@MainActor
public final class NowPlayingService: ServiceLifecycle {
    public static let key = ServiceKey<NowPlayingService>("nowPlaying")
    public enum Command: Sendable, Equatable { case playPause, next, previous, seek(Double) }

    public private(set) var track: MediaTrack?
    public let changes = Broadcast<MediaTrack?>()

    private let bridgeFolder: URL?
    private var process: Process?
    private var input: FileHandle?
    private var bridgeStart = Date.distantPast
    private var bridgeTrack: MediaTrack?
    private var fallbackTrack: MediaTrack?
    private var details: Task<Void, Never>?
    private var tokens: [NSObjectProtocol] = []
    private var quitObserver: (any NSObjectProtocol)?

    public init(bridgeFolder: URL? = Bundle.main.resourceURL?.appendingPathComponent("MediaBridge")) {
        self.bridgeFolder = bridgeFolder
    }

    public func start() {
        startBridge()
        let center = DistributedNotificationCenter.default()
        for (bundleID, name) in [("com.apple.Music", "com.apple.Music.playerInfo"),
                                 ("com.spotify.client", "com.spotify.client.PlaybackStateChanged")] {
            tokens.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] note in
                let track = NowPlayingService.parse(note.userInfo ?? [:], bundleID: bundleID)
                MainActor.assumeIsolated { self?.receiveFallback(track, from: bundleID) }
            })
        }
        // A player that crashed or was forced to quit never says it stopped.
        let app = NSWorkspace.applicationUserInfoKey
        quitObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let gone = (note.userInfo?[app] as? NSRunningApplication)?.bundleIdentifier else { return }
            MainActor.assumeIsolated { self?.receiveFallback(nil, from: gone) }
        }
    }

    public func stop() {
        for token in tokens { DistributedNotificationCenter.default().removeObserver(token) }
        tokens = []
        if let quitObserver { NSWorkspace.shared.notificationCenter.removeObserver(quitObserver) }
        quitObserver = nil
        details?.cancel()
        try? input?.close()
        process?.terminate()
        process = nil
        input = nil
        bridgeTrack = nil
        fallbackTrack = nil
        track = nil
    }

    public func send(_ command: Command) {
        if bridgeTrack != nil, let input {
            let line = switch command {
            case .playPause: "toggle"
            case .next: "next"
            case .previous: "previous"
            case .seek(let seconds): "seek \(seconds)"
            }
            try? input.write(contentsOf: Data((line + "\n").utf8))
        } else if let app = fallbackTrack?.bundleID {
            let verb = switch command {
            case .playPause: "playpause"
            case .next: "next track"
            case .previous: "previous track"
            case .seek(let seconds): "set player position to \(seconds)"
            }
            // Off the main thread: the first call waits for the Automation prompt.
            Task.detached { _ = NSAppleScript(source: "tell application id \"\(app)\" to \(verb)")?.executeAndReturnError(nil) }
        }
        // Move the UI at once; the player's own update follows and wins.
        guard var next = track else { return }
        let now = Date()
        next.elapsed = next.position(at: now)
        next.elapsedAt = now
        switch command {
        case .playPause: next.isPlaying.toggle()
        case .seek(let seconds): next.elapsed = seconds
        case .next, .previous: return
        }
        track = next
        changes.send(next)
    }

    /// Brings the playing app to the front.
    public func openPlayer() {
        guard let id = track?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func startBridge() {
        #if !APP_STORE
        guard let folder = bridgeFolder else { return }
        let script = folder.appendingPathComponent("media-bridge.pl").path
        let library = folder.appendingPathComponent("libUltiMedia.dylib").path
        guard FileManager.default.fileExists(atPath: script), FileManager.default.fileExists(atPath: library) else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script, library]
        let output = Pipe(), input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        // Writing to a bridge that just died must not kill the app.
        signal(SIGPIPE, SIG_IGN)

        let lines = LineBuffer()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            for line in lines.append(data) {
                guard let track = MediaTrack.parse(line: line) else { continue }
                // The main queue keeps updates in order; separate Tasks would not.
                DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.receiveBridge(track) } }
            }
        }
        process.terminationHandler = { [weak self] ended in
            let id = ended.processIdentifier
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.bridgeEnded(id) } }
        }
        do {
            try process.run()
            self.process = process
            self.input = input.fileHandleForWriting
            bridgeStart = Date()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
        }
        #endif
    }

    private func bridgeEnded(_ id: Int32) {
        // Stopped on purpose, and perhaps started again since.
        guard process?.processIdentifier == id else { return }
        process = nil
        input = nil
        bridgeTrack = nil
        update()
        // It worked before, so something killed it. One that ends at once can't work on this macOS.
        if Date().timeIntervalSince(bridgeStart) > 60 { startBridge() }
    }

    private func receiveBridge(_ new: MediaTrack?) {
        guard process != nil else { return }
        var new = new
        // Artwork often arrives a moment after the title; keep the old one for the same song.
        if new?.artwork == nil, let old = bridgeTrack, new?.isSameSong(as: old) == true { new?.artwork = old.artwork }
        bridgeTrack = new
        update()
    }

    private func receiveFallback(_ new: MediaTrack?, from bundleID: String) {
        if new == nil, fallbackTrack?.bundleID != bundleID { return }
        var new = new
        if new?.isSameSong(as: fallbackTrack) == true { new?.artwork = fallbackTrack?.artwork }
        fallbackTrack = new
        update()
        askPlayer()
    }

    /// The announcement has no artwork, and Music leaves out the position. The player answers
    /// both once the user has allowed it; this never brings up that question.
    private func askPlayer() {
        details?.cancel()
        guard bridgeTrack == nil, let asked = fallbackTrack, let player = asked.bundleID.flatMap(PlayerScript.Player.init) else { return }
        details = Task { [weak self] in
            // Skipping through songs shouldn't ask about each one.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let found = await PlayerScript.shared.details(of: player, artwork: asked.artwork == nil),
                  !Task.isCancelled, let self, var track = fallbackTrack, track.isSameSong(as: asked) else { return }
            if let position = found.position {
                track.elapsed = position
                track.elapsedAt = Date()
            }
            if let artwork = found.artwork { track.artwork = artwork }
            fallbackTrack = track
            update()
        }
    }

    private func update() {
        let next = bridgeTrack ?? fallbackTrack
        guard next != track else { return }
        track = next
        changes.send(next)
    }

    nonisolated static func parse(_ info: [AnyHashable: Any], bundleID: String) -> MediaTrack? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let milliseconds = (info["Total Time"] ?? info["Duration"]) as? NSNumber
        return MediaTrack(
            title: title,
            artist: info["Artist"] as? String ?? "",
            album: info["Album"] as? String ?? "",
            isPlaying: state == "Playing",
            duration: milliseconds.map { $0.doubleValue / 1000 },
            elapsed: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0,
            bundleID: bundleID
        )
    }
}

/// Splits a byte stream into lines. Only touched from one FileHandle's serial callback.
final class LineBuffer: @unchecked Sendable {
    private var buffer = Data()

    func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let end = buffer.firstIndex(of: 0x0A) {
            lines.append(Data(buffer[buffer.startIndex..<end]))
            buffer = Data(buffer[buffer.index(after: end)...])
        }
        return lines
    }
}
