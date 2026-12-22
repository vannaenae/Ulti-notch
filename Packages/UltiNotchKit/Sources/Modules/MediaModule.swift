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
        summary: "Artwork, controls and scrubbing for whatever is playing, browsers included.",
        symbolName: "music.note",
        surfaces: [.compact, .shelfWidget],
        commands: [
            CommandDescriptor(id: "playPause", title: "Play or pause music", keywords: ["music", "spotify", "pause", "resume"], symbolName: "playpause.fill"),
            CommandDescriptor(id: "next", title: "Next track", keywords: ["skip", "music"], symbolName: "forward.fill"),
            CommandDescriptor(id: "previous", title: "Previous track", keywords: ["back", "music"], symbolName: "backward.fill"),
        ],
        permissions: [
            PermissionRequirement(.automation, target: "com.apple.Music", reason: "Backup controls for Music if system media access stops working.", isRequired: false),
        ],
        services: [NowPlayingService.key.name],
        enabledByDefault: true,
        usesPrivateAPI: true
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
    public private(set) var isLoadingLyrics = false
    public var showsLyrics = UserDefaults.standard.bool(forKey: lyricsKey) {
        didSet {
            UserDefaults.standard.set(showsLyrics, forKey: Self.lyricsKey)
            loadLyrics()
        }
    }
    @ObservationIgnored private var settings: SettingsObserver?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?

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
        subscription = service.changes.subscribe { [weak self] in self?.update($0) }
        update(service.track)
        settings = SettingsObserver { [weak self] in
            let on = UserDefaults.standard.bool(forKey: Self.lyricsKey)
            if let self, on != showsLyrics { showsLyrics = on }
        }
    }

    public func deactivate() async {
        settings = nil
        if let subscription { service?.changes.unsubscribe(subscription) }
        pauseTask?.cancel()
        subscription = nil
        service = nil
        context = nil
    }

    public func send(_ command: NowPlayingService.Command) { service?.send(command) }
    public func openPlayer() { service?.openPlayer() }

    public func perform(command id: String) async {
        switch id {
        case "playPause": send(.playPause)
        case "next": send(.next)
        case "previous": send(.previous)
        default: break
        }
    }

    func update(_ new: MediaTrack?) {
        let old = track
        track = new
        if new?.artwork != old?.artwork {
            artwork = new?.artwork.flatMap(NSImage.init(data:))
            accent = artwork.flatMap(ArtworkTools.accent) ?? .white
        }
        if new?.isSameSong(as: old) != true { loadLyrics() }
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

    private func loadLyrics() {
        lyricsTask?.cancel()
        lyrics = []
        plainLyrics = nil
        lyricsFailed = false
        isLoadingLyrics = false
        guard showsLyrics, let track else { return }
        isLoadingLyrics = true
        lyricsTask = Task { [weak self] in
            // Skipping through songs shouldn't look up each one.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let found = await LyricsFetcher.fetch(track)
            guard !Task.isCancelled else { return }
            self?.setLyrics(found?.lines ?? [])
            self?.plainLyrics = found?.plain
            self?.lyricsFailed = found == nil
        }
    }

    func setLyrics(_ lines: [LyricLine]) {
        lyrics = lines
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

    public func shelfWidgetView() -> AnyView? { AnyView(MediaView(module: self)) }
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

                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(track.artist.isEmpty ? track.album : track.artist)
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    Spacer(minLength: 2)
                    ScrubBar(track: track, tint: module.accent) { module.send(.seek($0)) }
                    HStack(spacing: 2) {
                        Color.clear.frame(width: 23, height: 1)
                        Spacer(minLength: 0)
                        IslandButton("backward.fill", label: "Previous", size: 11) { module.send(.previous) }
                        IslandButton(track.isPlaying ? "pause.fill" : "play.fill", label: track.isPlaying ? "Pause" : "Play", size: 14) { module.send(.playPause) }
                        IslandButton("forward.fill", label: "Next", size: 11) { module.send(.next) }
                        Spacer(minLength: 0)
                        IslandButton(module.showsLyrics ? "quote.bubble.fill" : "quote.bubble",
                                     label: module.showsLyrics ? "Hide lyrics" : "Show lyrics (looks the song up on lrclib.net)", size: 11) {
                            module.showsLyrics.toggle()
                        }
                    }
                }
                .frame(height: 88)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note").font(.system(size: 22, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                Text("Nothing playing").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
    }
}
