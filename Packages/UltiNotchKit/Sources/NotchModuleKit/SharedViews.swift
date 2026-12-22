import SwiftUI

/// Decorative audio bars (real levels would need a screen-audio permission).
/// Moves only while playing; otherwise it costs nothing.
public struct EqualizerView: View {
    let isPlaying: Bool
    let tint: Color

    public init(isPlaying: Bool, tint: Color = .white) {
        self.isPlaying = isPlaying
        self.tint = tint
    }

    public var body: some View {
        Group {
            if isPlaying {
                TimelineView(.periodic(from: .now, by: 0.28)) { context in
                    bars(at: context.date).animation(.easeInOut(duration: 0.28), value: context.date)
                }
            } else {
                bars(at: nil)
            }
        }
        .accessibilityHidden(true)
    }

    private func bars(at date: Date?) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(tint).frame(width: 2.5, height: Self.height(i, date))
            }
        }
        .frame(height: 13)
    }

    private static func height(_ i: Int, _ date: Date?) -> CGFloat {
        guard let date else { return 3 }
        let t = date.timeIntervalSinceReferenceDate
        return 3 + 10 * abs(sin(t * 2.9 + Double(i) * 2.1) * cos(t * 1.3 + Double(i)))
    }
}

/// Round icon button used across the island. Grows a highlight on hover.
public struct IslandButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let action: () -> Void
    @State private var isHovering = false

    public init(_ symbol: String, label: String, size: CGFloat = 14, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size * 2.1, height: size * 2.1)
                .background(Circle().fill(.white.opacity(isHovering ? 0.14 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

public struct PressableStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// Small filled button for text actions.
public struct PillStyle: ButtonStyle {
    let tint: Color
    public init(tint: Color = .white.opacity(0.14)) { self.tint = tint }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(tint))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}
