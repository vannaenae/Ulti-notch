import NotchModuleKit
import Observation
import SwiftUI

/// Per-display presentation state.
@MainActor
@Observable
final class IslandModel {
    var state: IslandState = .collapsed
    var isAttention = false
    /// In full screen the island stays inside the black strip beside the camera.
    var isSlim = false
    var isDropTarget = false
    /// What replaces the page while something is dragged to the island.
    enum Overlay { case none, drop, snap, palette }
    var overlay = Overlay.none
    var snapTile: Int?
    /// The file tile under the pointer, while a file is held over the island.
    var dropTile: Int?
    var snapZone: CGRect?
    var display: DisplayGeometry
    var pageID: ModuleID?
    /// How big the open island is. Closed, it always matches the notch.
    var scale: CGFloat = 1
    /// The window has room for this size, so changing `scale` never resizes it.
    private let maxScale: CGFloat

    init(display: DisplayGeometry, maxScale: CGFloat = 1) {
        self.display = display
        self.maxScale = maxScale
    }

    var layout: IslandLayout { layout(at: scale) }
    private func layout(at scale: CGFloat) -> IslandLayout { IslandLayout().scaled(by: scale, header: headerHeight) }

    var notch: NotchShape { NotchGeometry.notch(on: display) }
    var windowFrame: CGRect { NotchGeometry.windowFrame(on: display, layout: layout(at: max(scale, maxScale))) }

    /// How far a slim island stops short of the camera's height.
    private static let slimBy: CGFloat = 5
    var closedHeight: CGFloat { notch.rect.height - (isSlim ? Self.slimBy : 0) }

    var headerHeight: CGFloat { max(30, notch.rect.height) }

    /// Layout pictures' area, measured from the island's top-left corner before `scale`.
    func snapArea(islandSize: CGSize) -> CGRect {
        CGRect(x: 0, y: headerHeight, width: islandSize.width, height: islandSize.height - headerHeight).applying(.init(scaleX: 1 / scale, y: 1 / scale))
    }

    /// The file tile at a place on the screen.
    func dropTile(at mouse: CGPoint, for content: IslandContent) -> Int? {
        guard state.isOpen else { return nil }
        let frame = islandFrame(for: content)
        let point = CGPoint(x: (mouse.x - frame.minX) / scale, y: (frame.maxY - mouse.y) / scale)
        return DropTiles.index(at: point, in: snapArea(islandSize: frame.size), count: content.dropActions.count)
    }

    func islandFrame(for content: IslandContent) -> CGRect {
        let primary = content.resolution.primary?.content
        let frame = NotchGeometry.islandFrame(
            for: state, on: display, layout: layout,
            wingWidth: primary?.wingWidth,
            showsHeadline: isAttention && !isSlim && primary?.headline != nil
        )
        if isSlim, !state.isOpen {
            return CGRect(x: frame.minX, y: frame.minY + Self.slimBy, width: frame.width, height: frame.height - Self.slimBy)
        }
        return frame
    }
}

struct IslandView: View {
    let model: IslandModel
    let content: IslandContent
    let preferences: IslandPreferences
    let onTap: () -> Void
    let onDragTargetChanged: (Bool) -> Void
    var onPaletteItem: (PaletteItem) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var motion: Animation {
        preferences.motion.animation(opening: model.state.isOpen, reduced: reduceMotion)
    }

    var body: some View {
        let window = model.windowFrame
        let frame = model.islandFrame(for: content)
        ZStack(alignment: .topLeading) {
            if model.state != .hidden {
                // Behind the island, so it never covers what that says. In full screen there's a film to watch.
                if let start = content.celebration, !model.isSlim {
                    ConfettiView(start: start, origin: CGPoint(x: frame.midX - window.minX, y: window.maxY - frame.minY), width: frame.width)
                }
                island(frame.size)
                    .offset(x: frame.minX - window.minX - flare, y: window.maxY - frame.maxY)
                    .transition(.opacity)
            }
        }
        .frame(width: window.width, height: window.height, alignment: .topLeading)
        .animation(motion, value: model.state)
        .animation(motion, value: frame)
        .environment(\.colorScheme, .dark)
    }

    /// Notch-sized islands have straight sides like the notch; a flare would make them wider.
    private var flare: CGFloat {
        switch model.state {
        case .hidden, .collapsed: 0
        case .peek: model.notch.kind == .hardware ? 6 : 0
        case .expanded, .panel: 12
        }
    }

    private func island(_ size: CGSize) -> some View {
        let shape = IslandShape(flare: flare, radius: model.state.isOpen ? preferences.corners.radius * model.scale : min(12, size.height / 2.4))
        return ZStack(alignment: .top) {
            background(shape)
            stateContent(size).frame(width: size.width, height: size.height, alignment: .top).clipped()
        }
        .frame(width: size.width + 2 * flare, height: size.height)
        .clipShape(shape)
        .contentShape(shape)
        .overlay {
            if model.isDropTarget && model.overlay != .drop {
                shape.stroke(Color.islandAccent, lineWidth: 2).transition(.opacity)
            }
        }
        .background(shape.fill(.black).shadow(color: .black.opacity(model.state.isOpen ? 0.45 : 0), radius: 14, y: 5).opacity(model.state.isOpen && !isGlass ? 1 : 0))
        .onTapGesture(perform: onTap)
        .dropDestination(for: URL.self) { urls, _ in
            guard let handler = content.onFileDrop else { return false }
            if let action = actionAtPointer { action.run(urls) } else { handler(urls) }
            return true
        } isTargeted: { onDragTargetChanged($0) }
        .contextMenu {
            Button("Settings…") { content.openSettings?() }
            Button("Quit UltiNotch") { NSApp.terminate(nil) }
        }
    }

    /// The tile a file was let go on, when the drop came to the island and not to the tile.
    private var actionAtPointer: DropAction? {
        model.dropTile(at: NSEvent.mouseLocation, for: content).map { content.dropActions[$0] }
    }

    private var isGlass: Bool { preferences.style == .glass && !reduceTransparency }

    @ViewBuilder
    private func background(_ shape: IslandShape) -> some View {
        if model.state.isOpen {
            IslandBackdrop(shape: shape, isGlass: isGlass, colour: preferences.background)
        } else {
            Color.black
        }
    }

    @ViewBuilder
    private func stateContent(_ size: CGSize) -> some View {
        switch model.state {
        case .hidden, .collapsed:
            Color.clear
        case .peek:
            if let primary = content.resolution.primary {
                compact(primary).transition(reduceMotion ? .opacity : .melt)
            }
        case .expanded, .panel:
            let headerHeight = model.headerHeight / model.scale
            VStack(spacing: 0) {
                if model.overlay == .none { header.frame(height: headerHeight) } else { Color.clear.frame(height: headerHeight) }
                if model.overlay == .drop {
                    DropActionsView(actions: content.dropActions, selected: model.dropTile, onTargetChanged: onDragTargetChanged)
                        .padding(EdgeInsets(top: DropTiles.top, leading: DropTiles.side, bottom: DropTiles.bottom, trailing: DropTiles.side))
                } else if model.overlay == .palette {
                    PaletteView(items: content.palette, onRun: onPaletteItem)
                        .padding(EdgeInsets(top: 2, leading: 14, bottom: 10, trailing: 14))
                } else if model.overlay == .none {
                    page.padding(EdgeInsets(top: 6, leading: 16, bottom: 14, trailing: 16))
                } else {
                    Spacer(minLength: 0)
                }
            }
            .overlay {
                if model.overlay == .snap {
                    SnapPickerView(area: model.snapArea(islandSize: size), selected: model.snapZone, selectedTile: model.snapTile)
                }
            }
            .foregroundStyle(.white)
            .frame(width: size.width / model.scale, height: size.height / model.scale)
            .scaleEffect(model.scale, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .transition(reduceMotion ? .opacity : .melt)
        }
    }

    // MARK: Compact

    private func compact(_ activity: LiveActivity) -> some View {
        let wing = CGFloat(activity.content.wingWidth)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                side(activity, .leading, activity.content.leading).frame(width: wing)
                Spacer(minLength: 0)
                side(activity, .trailing, activity.content.trailing).frame(width: wing)
            }
            .padding(.horizontal, model.notch.kind == .hardware ? 0 : 6)
            .frame(height: model.closedHeight)
            if model.isAttention, !model.isSlim, let headline = activity.content.headline {
                Group { if let typing = activity.content.typing { TypedText(text: headline, typing: typing) } else { Text(headline) } }
                    .font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    // The end can matter, like when a limit resets. A question's end is only the rest of a long command.
                    .minimumScaleFactor(activity.priority == .critical ? 1 : 0.75)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 16)
                    .frame(height: CGFloat(model.layout.headlineHeight) - 4)
                    .transition(reduceMotion ? .opacity : .melt)
            }
        }
        .id(activity.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity.content.accessibilityLabel)
    }

    @ViewBuilder
    private func side(_ activity: LiveActivity, _ side: CompactSide, _ glyph: Glyph) -> some View {
        if let custom = content.compactView?(activity, side) { custom } else { GlyphView(glyph: glyph) }
    }

    // MARK: Open

    private var current: ModulePage? {
        content.page(model.pageID)
    }

    /// Icons shrink when many features are on, so they never touch or slide under the camera.
    private var tabIconSize: CGFloat {
        let room = (CGFloat(model.layout.expandedWidth) - model.notch.rect.width) / 2 / model.scale - 10
        return min(18, tabHeight * 0.72, room / CGFloat(max(1, content.tabs.count)) * 0.72)
    }
    private var tabHeight: CGFloat { min(28, model.headerHeight / model.scale) }

    /// Tabs left of the camera, status right of it. The gap in the middle is the notch.
    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(content.tabs) { page in
                    TabButton(page: page, size: tabIconSize, height: tabHeight, isSelected: page.id == current?.id) { model.pageID = page.id }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.notch.rect.width / model.scale)
            HStack(spacing: 2) {
                if content.isFocused, let news = content.resolution.primary, news.priority == .critical {
                    Label(news.content.headline ?? news.content.accessibilityLabel, systemImage: "hand.raised.fill")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.orange).lineLimit(1).truncationMode(.tail)
                        .accessibilityLabel(news.content.accessibilityLabel)
                } else if let status = content.status { status }
                IslandButton("gearshape.fill", label: "Settings", size: 16) { content.openSettings?() }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var page: some View {
        if let current {
            current.view
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(current.id)
                .transition(reduceMotion ? .opacity : .melt)
                .animation(.spring(duration: 0.3), value: current.id)
        } else {
            VStack(spacing: 8) {
                Text("Everything is switched off").foregroundStyle(.white.opacity(0.6))
                Button("Open Settings") { content.openSettings?() }.buttonStyle(PillStyle())
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct Melt: ViewModifier {
    let amount: Double

    func body(content: Content) -> some View {
        content.blur(radius: 9 * amount).opacity(1 - amount).scaleEffect(1 - 0.08 * amount, anchor: .top)
    }
}

extension AnyTransition {
    /// Content comes into focus as the island grows, instead of popping in.
    static var melt: AnyTransition { .modifier(active: Melt(amount: 1), identity: Melt(amount: 0)) }
}

private struct TabButton: View {
    let page: ModulePage
    let size: CGFloat, height: CGFloat
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: page.symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(isSelected ? 1 : isHovering ? 0.8 : 0.45))
                .frame(minWidth: 11, maxWidth: 34).frame(height: height)
                .background(Capsule().fill(.white.opacity(isSelected ? 0.16 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovering = $0 }
        .help(page.title)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
