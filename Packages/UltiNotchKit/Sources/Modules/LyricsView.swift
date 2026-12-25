import NotchModuleKit
import SwiftUI

/// The song's words, gliding along so the line being sung stays in view.
struct LyricsView: View {
    let module: MediaModule
    var size: CGFloat = 12

    var body: some View {
        if let track = module.track, !module.lyrics.isEmpty {
            MovingLyrics(lines: module.lyrics, isTimed: true, track: track, size: size)
        } else if let track = module.track, let plain = module.plainLyrics {
            MovingLyrics(lines: Lyrics.estimated(plain, duration: track.duration ?? 0), isTimed: false, track: track, size: size)
        } else {
            Text(module.track == nil ? "Play a song for lyrics" : module.isLoadingLyrics ? "Finding lyrics…"
                : module.lyricsFailed ? "Couldn't reach the lyrics site" : "No lyrics for this song")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct MovingLyrics: View {
    let lines: [LyricLine]
    /// False when the times are a guess: the words move, but no line is picked out.
    let isTimed: Bool
    let track: MediaTrack
    let size: CGFloat
    @State private var current: Int?

    /// Start over when the song, its position or its state changes.
    private struct Moment: Equatable {
        var lines: [LyricLine], elapsed: Double, at: Date, rate: Double, isPlaying: Bool
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(lines.indices, id: \.self) { i in
                        let isCurrent = isTimed && i == current
                        Text(lines[i].text.isEmpty && isTimed ? "♪" : lines[i].text)
                            .font(.system(size: size, weight: isCurrent ? .bold : .medium))
                            .foregroundStyle(.white.opacity(isCurrent ? 1 : isTimed ? 0.35 : 0.8))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 6)
                // Room for the last line to clear the fade below.
                .padding(.bottom, 40)
            }
            .onChange(of: current) { old, new in
                // The first time it's already there; after that it glides.
                withAnimation(old == nil ? nil : .smooth(duration: 0.5)) { proxy.scrollTo(new ?? 0, anchor: UnitPoint(x: 0, y: 0.35)) }
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .task(id: Moment(lines: lines, elapsed: track.elapsed, at: track.elapsedAt, rate: track.rate, isPlaying: track.isPlaying)) { await follow() }
    }

    /// Sleeps from line to line, so nothing runs in between.
    private func follow() async {
        guard isTimed || track.duration != nil else { return }
        while !Task.isCancelled {
            let position = track.position(at: Date())
            current = Lyrics.currentIndex(lines, at: position)
            guard track.isPlaying, let wait = Lyrics.untilNext(lines, at: position) else { return }
            try? await Task.sleep(for: .seconds(max(0.02, wait / track.rate)))
        }
    }
}

/// Card for the lock screen: the player, and lyrics when they're on.
public struct LockScreenCard: View {
    let module: MediaModule
    public static let width: CGFloat = 340

    public init(module: MediaModule) { self.module = module }

    public static func size(for module: MediaModule) -> CGSize { CGSize(width: width, height: module.showsLyrics ? 250 : 120) }

    public var body: some View {
        VStack(spacing: 14) {
            MediaView(module: module).frame(height: 88)
            if module.showsLyrics { LyricsView(module: module, size: 15) }
        }
        .padding(16)
        .frame(width: Self.width, height: Self.size(for: module).height)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.black.opacity(0.72)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
    }
}
