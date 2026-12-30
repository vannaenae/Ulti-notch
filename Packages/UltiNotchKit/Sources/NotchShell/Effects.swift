import NotchModuleKit
import SwiftUI

/// A headline that types itself. All of it is there from the start, unseen, so nothing moves along.
struct TypedText: View {
    let text: String
    let typing: Typing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Text(text)
        } else {
            // One step for each letter and then no more.
            TimelineView(.explicit((0...text.count).map { typing.start.addingTimeInterval(Double($0) / typing.speed + 0.001) })) { context in
                let shown = min(text.count, typing.letters(at: context.date))
                Text(text.prefix(shown)) + Text(text.dropFirst(shown)).foregroundColor(.clear)
            }
        }
    }
}

/// Falls from `origin`, the middle of the notch's lower edge. A soft glow instead for people who don't want things to move.
struct ConfettiView: View {
    let start: Date
    let origin: CGPoint
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colours: [Color] = [.pink, .orange, .yellow, .green, .cyan, .purple]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { context in
            let time = context.date.timeIntervalSince(start)
            if reduceMotion {
                EllipticalGradient(colors: [.islandAccent, .clear]).frame(width: width + 120, height: 96)
                    .opacity(0.8 * sin(.pi * min(1, max(0, time / Confetti.duration)))).position(origin)
            } else {
                Canvas { canvas, _ in
                    for i in 0..<Confetti.count {
                        let piece = Confetti.piece(i, at: time, width: width)
                        var paper = canvas
                        paper.opacity = piece.opacity
                        paper.translateBy(x: origin.x + piece.x, y: origin.y + piece.y)
                        paper.rotate(by: .degrees(piece.turn))
                        paper.fill(Path(CGRect(x: -3, y: -1.75, width: 6, height: 3.5)), with: .color(Self.colours[piece.colour % Self.colours.count]))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The open notch's own surface. The top is always solid black, so the camera never shows.
struct IslandBackdrop: View {
    let shape: IslandShape
    let isGlass: Bool
    let colour: IslandBackground

    var body: some View {
        if isGlass {
            BehindWindowBlur()
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.18),
                                   .init(color: .black.opacity(0.62), location: 0.6), .init(color: .black.opacity(0.42), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            shape.stroke(LinearGradient(colors: [.clear, .white.opacity(0.28)], startPoint: .center, endPoint: .bottom), lineWidth: 1)
        } else {
            LinearGradient(stops: [.init(color: .black, location: 0.22), .init(color: colour.colour, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

public extension IslandBackground {
    var colour: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }
}

/// A small notch for Settings that opens again each time a choice changes.
public struct LookPreview: View {
    let preferences: IslandPreferences
    @State private var isOpen = true
    @State private var opening: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(preferences: IslandPreferences) { self.preferences = preferences }

    public var body: some View {
        let isGlass = preferences.style == .glass && !reduceTransparency
        let shape = IslandShape(flare: isOpen ? 9 : 0, radius: isOpen ? preferences.corners.radius * 0.75 : 8)
        ZStack(alignment: .top) {
            LinearGradient(colors: [.blue.opacity(0.55), .purple.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack(alignment: .top) {
                if isOpen { IslandBackdrop(shape: shape, isGlass: isGlass, colour: preferences.background) } else { Color.black }
                sample.opacity(isOpen ? 1 : 0)
            }
            .frame(width: isOpen ? 318 : 110, height: isOpen ? 100 : 22)
            .clipShape(shape)
        }
        .frame(height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .environment(\.colorScheme, .dark)
        .onChange(of: preferences.look) { _, _ in show() }
        .accessibilityHidden(true)
    }

    private var sample: some View {
        VStack(spacing: 9) {
            HStack {
                Image(systemName: "house.fill")
                Image(systemName: "timer").opacity(0.45)
                Spacer()
                Image(systemName: "gearshape.fill").opacity(0.8)
            }
            .font(.system(size: 10, weight: .semibold)).frame(height: 22)
            Text("This is how words look").font(.system(size: 12, weight: .semibold))
            HStack(spacing: 6) {
                Button("Selected") {}.buttonStyle(PillStyle(tint: .islandAccent))
                Button("Other") {}.buttonStyle(PillStyle())
            }
            .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .frame(width: 318)
    }

    private func show() {
        opening?.cancel()
        isOpen = false
        opening = Task {
            try? await Task.sleep(for: .milliseconds(180))
            // Changed again already: this one still has to open it.
            withAnimation(preferences.motion.animation(opening: true, reduced: reduceMotion)) { isOpen = true }
        }
    }
}
