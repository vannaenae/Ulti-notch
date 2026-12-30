import AppKit
import NotchModuleKit
import Observation
import Services
import SwiftUI

@MainActor
@Observable
public final class MediaModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.media",
        name: "Now Playing",
        summary: Edition.isAppStore ? "Artwork, controls and scrubbing for Apple Music and Spotify." : "Artwork, controls and scrubbing for whatever is playing, browsers included.",
        symbolName: "music.note",
        commands: [
            CommandDescriptor(id: "playPause", title: "Play or pause music", keywords: ["music", "spotify", "pause", "resume"], symbolName: "playpause.fill"),
            CommandDescriptor(id: "next", title: "Next track", keywords: ["skip", "music"], symbolName: "forward.fill"),
            CommandDescriptor(id: "previous", title: "Previous track", keywords: ["back", "music"], symbolName: "backward.fill"),
            CommandDescriptor(id: "shuffle", title: "Shuffle on or off", keywords: ["music", "spotify", "random"], symbolName: "shuffle"),
        ] + (Edition.isAppStore ? [] : [
            CommandDescriptor(id: "like", title: "Like or unlike this song", keywords: ["spotify", "heart", "save"], symbolName: "heart.fill"),
        ]),
        permissions: [
            PermissionRequirement(.automation, target: "com.apple.Music", reason: Edition.isAppStore ? "Artwork and controls for Music and Spotify." : "Shuffle in Music and Spotify, and backup controls if system media access stops working.", isRequired: false),
        ],
        services: [NowPlayingService.key.name] + (Edition.isAppStore ? [] : [SpotifyService.key.name]),
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { MediaModule() }
    }

    /// Settings key: show the title under the notch when the song changes. Off by default.
    public static let announceKey = "media.announceSongs"

    /// Settings key: synced lyrics from lrclib.net. Off until the user turns it on, because
    /// it sends the song's title and artist to that site.
    public static let lyricsKey = "media.lyrics"

    public private(set) var lyrics: [LyricLine] = []
    /// The words alone, when nobody has timed them.
    public private(set) var plainLyrics: String?
    public private(set) var lyricsFailed = false
    /// Known to have no words.
    public private(set) var isInstrumental = false
    public private(set) var isLoadingLyrics = false
    public var showsLyrics = !Edition.isAppStore && UserDefaults.standard.bool(forKey: lyricsKey) {
        didSet {
            UserDefaults.standard.set(showsLyrics, forKey: Self.lyricsKey)
            loadLyrics()
        }
    }
    @ObservationIgnored private var settings: SettingsObserver?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?

    /// Nil until the player has been asked, which needs the user's permission.
    public internal(set) var isShuffling: Bool?
    public internal(set) var isLiked = false
    /// Spotify's or Music's own volume. Nil while it isn't known, and always for other players: macOS has no way to ask them.
    public internal(set) var volume: Int?
    /// The volume takes the position bar's place.
    var showsVolume = false
    /// Spotify and Music, when both are open.
    private(set) var otherPlayers: [PlayerScript.Player] = []
    @ObservationIgnored private var volumeTask: Task<Void, Never>?
    @ObservationIgnored private var wantedVolume: Int?
    public private(set) var isSpotifyConnected = false
    /// Why the last like or sign-in didn't work.
    public private(set) var spotifyProblem: String?
    /// Opens this feature's settings, where Spotify is connected.
    @ObservationIgnored public var openSettings: (() -> Void)?
    @ObservationIgnored private var spotify: SpotifyService?
    @ObservationIgnored private var spotifyTrack: String?
    @ObservationIgnored private var playerTask: Task<Void, Never>?

    public private(set) var track: MediaTrack?
    public private(set) var artwork: NSImage?
    public private(set) var accent: Color = .white
    @ObservationIgnored private var context: ModuleContext?
    @ObservationIgnored private var service: NowPlayingService?
    @ObservationIgnored private var subscription: Int?
    @ObservationIgnored private var isShowing = false
    @ObservationIgnored private var pauseTask: Task<Void, Never>?

    public init() {}

    public func activate(context: ModuleContext) async throws {
        self.context = context
        guard let service = context.acquire(NowPlayingService.key) else { return }
        self.service = service
        spotify = context.acquire(SpotifyService.key)
        isSpotifyConnected = spotify?.isConnected ?? false
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.track)
        settings = SettingsObserver { [weak self] in
            let on = !Edition.isAppStore && UserDefaults.standard.bool(forKey: Self.lyricsKey)
            if let self, on != showsLyrics { showsLyrics = on }
        }
    }

    public func deactivate() async {
        settings = nil
        if let subscription { service?.changes.unsubscribe(subscription) }
        pauseTask?.cancel()
        playerTask?.cancel()
        subscription = nil
        service = nil
        spotify = nil
        isSpotifyConnected = false
        context = nil
    }

    public func send(_ command: NowPlayingService.Command) { service?.send(command) }
    public func openPlayer() { service?.openPlayer() }

    public func perform(command id: String) async {
        switch id {
        case "playPause": send(.playPause)
        case "next": send(.next)
        case "previous": send(.previous)
        case "shuffle": toggleShuffle()
        case "like": toggleLike()
        default: break
        }
    }

    func update(_ new: MediaTrack?) {
        let old = track
        track = new
        if new?.artwork != old?.artwork {
            artwork = new?.artwork.flatMap(ArtworkTools.cover)
            accent = artwork.flatMap(ArtworkTools.accent) ?? .white
        }
        if new?.isSameSong(as: old) != true {
            loadLyrics()
            isLiked = false
            spotifyTrack = nil
            if new?.bundleID != old?.bundleID {
                isShuffling = nil
                volume = nil
                showsVolume = false
            }
            refreshPlayer()
        }
        pauseTask?.cancel()
        guard let context else { return }
        guard let new else { return hide() }

        if new.isPlaying {
            isShowing = true
            publish(new, isNew: !new.isSameSong(as: old) && old != nil, in: context)
        } else if isShowing {
            // Stay a few seconds after a pause so resuming is one glance away, then get out of the way.
            publish(new, isNew: false, in: context)
            pauseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.hide()
            }
        }
    }

    // MARK: Shuffle and like

    /// Shuffle works in these two; other players don't offer it to other apps.
    var player: PlayerScript.Player? { track?.bundleID.flatMap(PlayerScript.Player.init) }

    /// Asks the player for what macOS doesn't pass on. Never brings up a permission question.
    func refreshPlayer() {
        // This runs each time the player is shown, and the connection may be back by now.
        if lyricsFailed { loadLyrics() }
        playerTask?.cancel()
        guard context != nil else { return }
        let running = PlayerScript.running
        otherPlayers = running.count > 1 ? running.filter { $0 != player } : []
        guard let player else { return }
        playerTask = Task { [weak self] in
            // Skipping through songs shouldn't ask about each one.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let state = await PlayerScript.shared.state(of: player), !Task.isCancelled else { return }
            await self?.show(state)
        }
    }

    private func show(_ state: PlayerScript.State) async {
        isShuffling = state.isShuffling
        spotifyTrack = state.spotifyTrack
        // While it's being changed, the slider knows best.
        if volumeTask == nil { volume = state.volume }
        guard let id = state.spotifyTrack, let spotify, spotify.isConnected else { return }
        let liked = try? await spotify.isLiked(id)
        isSpotifyConnected = spotify.isConnected
        if let liked, spotifyTrack == id { isLiked = liked }
    }

    func toggleShuffle() {
        guard let player else { return }
        Task {
            if await PlayerScript.shared.wasRefused(player) { return openAutomationSettings() }
            if let state = await PlayerScript.shared.toggleShuffle(player) { isShuffling = state.isShuffling }
        }
    }

    /// Opens the slider, or shows where to allow it.
    func toggleVolume() {
        guard let player else { return }
        if showsVolume || volume != nil { return showsVolume.toggle() }
        Task {
            if await PlayerScript.shared.wasRefused(player) { return openAutomationSettings() }
            guard let state = await PlayerScript.shared.state(of: player, askFirst: true), let now = state.volume, player == self.player else { return }
            volume = now
            showsVolume = true
        }
    }

    /// A drag asks for many; the player gets the latest each time it's ready for one.
    func setVolume(_ new: Int) {
        guard let player else { return }
        volume = new
        wantedVolume = new
        guard volumeTask == nil else { return }
        volumeTask = Task {
            while let next = wantedVolume {
                wantedVolume = nil
                guard await PlayerScript.shared.setVolume(next, of: player) else { break }
            }
            wantedVolume = nil
            volumeTask = nil
        }
    }

    /// Pauses this player and plays the other.
    func switchTo(_ other: PlayerScript.Player) {
        Task {
            if await PlayerScript.shared.wasRefused(other) { return openAutomationSettings() }
            _ = await PlayerScript.shared.play(other)
        }
    }

    /// macOS asks about each player once. After a no, this is the only way back.
    private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) }
    }

    func toggleLike() {
        guard player == .spotify, let spotify else { return }
        guard spotify.isConnected else { openSettings?(); return }
        Task {
            if spotifyTrack == nil {
                if await PlayerScript.shared.wasRefused(.spotify) { return openAutomationSettings() }
                spotifyTrack = await PlayerScript.shared.state(of: .spotify, askFirst: true)?.spotifyTrack
            }
            guard let id = spotifyTrack else { return }
            let liked = !isLiked
            isLiked = liked
            do {
                try await spotify.setLiked(liked, id)
                spotifyProblem = nil
            } catch {
                if spotifyTrack == id { isLiked = !liked }
                report(error)
                openSettings?()
            }
        }
    }

    func connectSpotify(clientID: String) {
        guard let spotify else { return }
        spotifyProblem = nil
        Task {
            do { try await spotify.connect(clientID: clientID) } catch { report(error) }
            isSpotifyConnected = spotify.isConnected
            // Asked here, while the user is setting this up, not in the middle of a song.
            if spotify.isConnected { _ = await PlayerScript.shared.state(of: .spotify, askFirst: true) }
            refreshPlayer()
        }
    }

    func disconnectSpotify() {
        spotify?.disconnect()
        isSpotifyConnected = false
        isLiked = false
    }

    private func report(_ error: any Error) {
        isSpotifyConnected = spotify?.isConnected ?? false
        switch error {
        case SpotifyService.Failure.cancelled: spotifyProblem = nil
        case SpotifyService.Failure.signedOut: spotifyProblem = "Please connect again."
        case SpotifyService.Failure.message(let text): spotifyProblem = text
        default: spotifyProblem = "Couldn't reach Spotify."
        }
    }

    private func loadLyrics() {
        lyricsTask?.cancel()
        lyrics = []
        plainLyrics = nil
        lyricsFailed = false
        isInstrumental = false
        isLoadingLyrics = false
        guard showsLyrics, let track else { return }
        isLoadingLyrics = true
        lyricsTask = Task { [weak self] in
            // Skipping through songs shouldn't look up each one.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let found = await LyricsFetcher.fetch(track)
            guard !Task.isCancelled else { return }
            self?.setLyrics(found?.lines ?? [], plain: found?.plain, isInstrumental: found?.isInstrumental ?? false)
            self?.lyricsFailed = found == nil
        }
    }

    func setLyrics(_ lines: [LyricLine], plain: String? = nil, isInstrumental: Bool = false) {
        lyrics = lines
        plainLyrics = plain
        self.isInstrumental = isInstrumental
        isLoadingLyrics = false
    }

    private func hide() {
        isShowing = false
        context?.withdraw(key: "nowPlaying")
    }

    private func publish(_ track: MediaTrack, isNew: Bool, in context: ModuleContext) {
        let announce = isNew && UserDefaults.standard.bool(forKey: Self.announceKey)
        let line = track.artist.isEmpty ? track.title : "\(track.title) – \(track.artist)"
        context.publish(
            key: "nowPlaying",
            content: ActivityContent(
                leading: .artwork(key: "nowPlaying"),
                trailing: .equalizer(isPlaying: track.isPlaying),
                accessibilityLabel: "\(track.isPlaying ? "Playing" : "Paused"): \(line)",
                headline: announce ? line : nil
            ),
            requestsPeek: announce
        )
    }

    public func compactView(for activity: LiveActivity, side: CompactSide) -> AnyView? {
        switch side {
        case .leading: AnyView(ArtworkView(module: self, size: 18, radius: 4.5))
        case .trailing: AnyView(CompactEqualizer(module: self))
        }
    }
}

struct CompactEqualizer: View {
    let module: MediaModule
    var body: some View { EqualizerView(isPlaying: module.track?.isPlaying ?? false, tint: module.accent) }
}

struct ArtworkView: View {
    let module: MediaModule
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let artwork = module.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else if let icon = ArtworkTools.appIcon(bundleID: module.track?.bundleID) {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.45, weight: .medium))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.1))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct MediaView: View {
    let module: MediaModule

    var body: some View {
        if let track = module.track {
            HStack(spacing: 12) {
                Button { module.openPlayer() } label: {
                    ArtworkView(module: module, size: 80, radius: 11)
                        .background(
                            RoundedRectangle(cornerRadius: 11).fill(module.accent).blur(radius: 16).opacity(track.isPlaying ? 0.45 : 0)
                        )
                        .scaleEffect(track.isPlaying ? 1 : 0.92)
                        .animation(.spring(duration: 0.45, bounce: 0.3), value: track.isPlaying)
                }
                .buttonStyle(.plain)
                .help("Open player")
                .accessibilityLabel("Open player")
                .overlay(alignment: .bottomTrailing) { SourceBadge(module: module, bundleID: track.bundleID).offset(x: 5, y: 5) }

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(track.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                            Text(track.artist.isEmpty ? track.album : track.artist)
                                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        }
                        if module.player == .spotify, !Edition.isAppStore {
                            Spacer(minLength: 0)
                            IslandButton(module.isLiked ? "heart.fill" : "heart",
                                         label: module.isLiked ? "Unlike" : module.isSpotifyConnected ? "Like" : "Connect Spotify to like songs", size: 14) { module.toggleLike() }
                                .foregroundStyle(module.isLiked ? Color.green : .white)
                        }
                    }
                    Spacer(minLength: 2)
                    if module.showsVolume, let volume = module.volume {
                        VolumeBar(volume: volume, tint: module.accent) { module.setVolume($0) }
                    } else if (track.duration ?? 0) > 0 {
                        ScrubBar(track: track, tint: module.accent) { module.send(.seek($0)) }
                    } else {
                        // Radio and live streams have no end, so there's nothing to seek in.
                        Text("Live").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).frame(height: 22)
                    }
                    HStack(spacing: 2) {
                        if module.player != nil {
                            IslandButton("shuffle", label: module.isShuffling == true ? "Turn shuffle off" : "Shuffle", size: 13) { module.toggleShuffle() }
                                .foregroundStyle(module.isShuffling == true ? Color.green : .white)
                        } else {
                            Color.clear.frame(width: 27, height: 1)
                        }
                        Spacer(minLength: 0)
                        IslandButton("backward.fill", label: "Previous", size: 13) { module.send(.previous) }
                        IslandButton(track.isPlaying ? "pause.fill" : "play.fill", label: track.isPlaying ? "Pause" : "Play", size: 16) { module.send(.playPause) }
                        IslandButton("forward.fill", label: "Next", size: 13) { module.send(.next) }
                        Spacer(minLength: 0)
                        if module.player != nil {
                            IslandButton(module.showsVolume ? "speaker.wave.2.fill" : "speaker.wave.2", label: module.showsVolume ? "Show position" : "\(module.player?.name ?? "") volume", size: 13) { module.toggleVolume() }
                        }
                        if Edition.isAppStore {
                            Color.clear.frame(width: 27, height: 1)
                        } else {
                            IslandButton(module.showsLyrics ? "quote.bubble.fill" : "quote.bubble",
                                         label: module.showsLyrics ? "Hide lyrics" : "Show lyrics (looks the song up on lrclib.net)", size: 13) {
                                module.showsLyrics.toggle()
                            }
                        }
                    }
                }
                .frame(height: 88)
            }
            .onAppear { module.refreshPlayer() }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note").font(.system(size: 22, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                Text("Nothing playing").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Which app is playing. With Spotify and Music both open, it switches between them.
private struct SourceBadge: View {
    let module: MediaModule
    let bundleID: String?

    var body: some View {
        // Without artwork the big picture is already the app's icon.
        if module.artwork != nil, let icon = ArtworkTools.appIcon(bundleID: bundleID) {
            let name = ArtworkTools.appName(bundleID: bundleID) ?? "this app"
            if module.otherPlayers.isEmpty {
                picture(icon).help("Playing in \(name)").accessibilityLabel("Playing in \(name)")
            } else {
                Menu {
                    ForEach(module.otherPlayers, id: \.self) { other in Button("Play in \(other.name) instead") { module.switchTo(other) } }
                } label: { picture(icon) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Playing in \(name). Click to switch.").accessibilityLabel("Playing in \(name). Switch player")
            }
        }
    }

    private func picture(_ icon: NSImage) -> some View {
        Image(nsImage: icon).resizable().scaledToFit().frame(width: 28, height: 28).shadow(color: .black.opacity(0.5), radius: 2)
    }
}

/// As tall as the position bar, so nothing moves when they swap.
private struct VolumeBar: View {
    let volume: Int
    let tint: Color
    let set: (Int) -> Void

    var body: some View {
        VStack(spacing: 1) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(tint).frame(width: max(0, geo.size.width * Double(volume) / 100))
                }
                .frame(height: 7)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { set(Int((min(1, max(0, $0.location.x / geo.size.width)) * 100).rounded())) })
            }
            .frame(height: 10)
            HStack {
                Text("Volume")
                Spacer()
                Text("\(volume)%")
            }
            .font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.5))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(volume) percent")
        .accessibilityAdjustableAction { set(min(100, max(0, volume + ($0 == .increment ? 5 : -5)))) }
    }
}

/// Position bar. Redraws twice a second only while playing and on screen; drag to seek.
struct ScrubBar: View {
    let track: MediaTrack
    let tint: Color
    let seek: (Double) -> Void
    @State private var dragFraction: Double?
    @State private var isHovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !track.isPlaying)) { context in
            let duration = track.duration ?? 0
            let position = dragFraction.map { $0 * duration } ?? track.position(at: track.isPlaying ? context.date : track.elapsedAt)
            let fraction = duration > 0 ? position / duration : 0
            VStack(spacing: 1) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(tint).frame(width: max(0, geo.size.width * fraction))
                    }
                    .frame(height: isHovering || dragFraction != nil ? 7 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { dragFraction = min(1, max(0, $0.location.x / geo.size.width)) }
                            .onEnded { _ in
                                if let dragFraction, duration > 0 { seek(dragFraction * duration) }
                                dragFraction = nil
                            },
                        isEnabled: duration > 0
                    )
                }
                .frame(height: 10)
                .onHover { isHovering = $0 }
                .animation(.spring(duration: 0.2), value: isHovering)
                HStack {
                    Text(formatPlaybackTime(position))
                    Spacer()
                    Text(duration > 0 ? "-" + formatPlaybackTime(duration - position) : "")
                }
                .font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.5))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(formatPlaybackTime(position))
            .accessibilityAdjustableAction { direction in
                if duration > 0 { seek(min(duration, max(0, position + (direction == .increment ? 10 : -10)))) }
            }
        }
    }
}
