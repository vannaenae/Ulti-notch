import NotchModuleKit
import SwiftUI

/// The line being sung, with its neighbours. Moves with the song's position.
struct LyricsView: View {
    let module: MediaModule
    var lineCount = 5
    var size: CGFloat = 12

    var body: some View {
        if let track = module.track, !module.lyrics.isEmpty {
            TimelineView(.animation(minimumInterval: 0.3, paused: !track.isPlaying)) { context in
                let current = Lyrics.currentIndex(module.lyrics, at: track.position(at: track.isPlaying ? context.date : track.elapsedAt))
                let first = max(0, (current ?? 0) - 1)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(module.lyrics[first..<min(module.lyrics.count, first + lineCount)]) { line in
                        let isCurrent = current.map { module.lyrics[$0] == line } ?? false
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: size, weight: isCurrent ? .bold : .medium))
                            .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.35))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .animation(.spring(duration: 0.4), value: current)
                // Long lines overflow this box instead of stretching the island's layout.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            }
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        } else if module.track != nil, let plain = module.plainLyrics {
            ScrollView(showsIndicators: false) {
                Text(plain).font(.system(size: size, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text(module.track == nil ? "Play a song for lyrics" : module.isLoadingLyrics ? "Finding lyrics…"
                : module.lyricsFailed ? "Couldn't reach the lyrics site" : "No lyrics for this song")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
