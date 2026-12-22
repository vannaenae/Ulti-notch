import SwiftUI

/// Decorative audio bars (real levels would need a screen-audio permission).
/// Core Animation plays them in the window server, so they cost this app no CPU.
public struct EqualizerView: NSViewRepresentable {
    let isPlaying: Bool
    let tint: Color

    public init(isPlaying: Bool, tint: Color = .white) {
        self.isPlaying = isPlaying
        self.tint = tint
    }

    public func makeNSView(context: Context) -> EqualizerBars { EqualizerBars() }

    public func updateNSView(_ view: EqualizerBars, context: Context) {
        view.update(isPlaying: isPlaying, tint: NSColor(tint).cgColor)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: EqualizerBars, context: Context) -> CGSize? {
        EqualizerBars.size
    }
}

public final class EqualizerBars: NSView {
    static let size = CGSize(width: 16, height: 13)
    private let bars = (0..<4).map { _ in CALayer() }
    private var isPlaying = false

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: 3)
            bar.position = CGPoint(x: 1.25 + CGFloat(i) * 4.5, y: Self.size.height / 2)
            bar.cornerRadius = 1.25
            layer?.addSublayer(bar)
        }
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func update(isPlaying: Bool, tint: CGColor) {
        bars.forEach { $0.backgroundColor = tint }
        guard isPlaying != self.isPlaying else { return }
        self.isPlaying = isPlaying
        animate()
    }

    /// Leaving the screen drops layer animations, so start them again on return.
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { animate() }
    }

    private func animate() {
        let patterns: [[CGFloat]] = [[4, 11, 6, 13, 5, 9, 4], [9, 5, 13, 7, 11, 4, 9], [6, 13, 4, 10, 6, 12, 6], [10, 4, 8, 12, 5, 10, 10]]
        for (bar, heights) in zip(bars, patterns) {
            bar.removeAllAnimations()
            bar.bounds.size.height = isPlaying ? heights[1] : 3
            guard isPlaying, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            animation.values = heights
            animation.duration = 1.9
            animation.repeatCount = .infinity
            animation.calculationMode = .cubic
            animation.isRemovedOnCompletion = false
            bar.add(animation, forKey: "level")
        }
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
