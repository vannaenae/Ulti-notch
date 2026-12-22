import SwiftUI

/// The notch silhouette: the top corners flare outwards into the screen edge, the bottom
/// corners round inwards. Radii animate, so the closed notch melts into the open island.
/// The flare is drawn inside `rect`, so callers widen the frame by `flare` on each side.
struct IslandShape: Shape {
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, radius) }
        set { (flare, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let f = max(0, min(flare, rect.width / 4, rect.height / 2))
        let r = max(0, min(radius, rect.height - f, rect.width / 2 - f))
        let left = rect.minX + f, right = rect.maxX - f
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + f), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - r))
        // Slightly longer than a circular arc: reads as Apple's continuous corner.
        path.addCurve(to: CGPoint(x: left + r, y: rect.maxY),
                      control1: CGPoint(x: left, y: rect.maxY - r * 0.38), control2: CGPoint(x: left + r * 0.38, y: rect.maxY))
        path.addLine(to: CGPoint(x: right - r, y: rect.maxY))
        path.addCurve(to: CGPoint(x: right, y: rect.maxY - r),
                      control1: CGPoint(x: right - r * 0.38, y: rect.maxY), control2: CGPoint(x: right, y: rect.maxY - r * 0.38))
        path.addLine(to: CGPoint(x: right, y: rect.minY + f))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Blur of whatever is behind the island's window.
struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
