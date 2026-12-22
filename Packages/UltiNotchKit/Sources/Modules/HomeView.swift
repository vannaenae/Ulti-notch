import SwiftUI

/// Home page: the player takes the room, the calendar sits beside it.
public struct HomeView: View {
    let media: MediaModule?
    let calendar: CalendarModule?

    public init(media: MediaModule?, calendar: CalendarModule?) {
        self.media = media
        self.calendar = calendar
    }

    private var showsLyrics: Bool { media?.showsLyrics == true && media?.track != nil }

    public var body: some View {
        HStack(spacing: 12) {
            if let media { MediaView(module: media).frame(maxWidth: .infinity) }
            if (media != nil && calendar != nil) || showsLyrics { Divider().overlay(.white.opacity(0.08)) }
            if showsLyrics, let media {
                LyricsView(module: media).frame(width: 165)
            } else if let calendar { CalendarView(module: calendar).frame(maxWidth: media == nil ? .infinity : 150) }
        }
        .frame(maxHeight: .infinity)
    }
}
