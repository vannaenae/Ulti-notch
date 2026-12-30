import AppKit
import NotchModuleKit
import SwiftUI

/// Tiles shown while a file is held over the island: let go on one to run it.
struct DropActionsView: View {
    let actions: [DropAction]
    /// The tile under the pointer. Not asked of the tiles: macOS 26 can leave them unaware of a file held over them.
    let selected: Int?
    let onTargetChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: DropTiles.gap) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                DropTile(action: action, isTargeted: index == selected, onTargetChanged: onTargetChanged)
            }
        }
    }
}

private struct DropTile: View {
    let action: DropAction
    let isTargeted: Bool
    let onTargetChanged: (Bool) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: action.symbol).font(.system(size: 22, weight: .medium))
            Text(action.title).font(.system(size: 11, weight: .medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white.opacity(isTargeted ? 1 : 0.75))
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(isTargeted ? Color.islandAccent : .white.opacity(0.08)))
        .scaleEffect(isTargeted ? 1.03 : 1)
        .animation(.spring(duration: 0.2), value: isTargeted)
        // Inside the drop target: around it, macOS 26 may give the drop to the island instead.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(action.title)
        .accessibilityIdentifier("drop.\(action.id)")
        .dropDestination(for: URL.self) { urls, _ in
            action.run(urls)
            return true
        } isTargeted: { onTargetChanged($0) }
    }
}

/// Little pictures of window layouts. Purely drawn: the controller tests the mouse against
/// `SnapPicker`, since a dragged window sends us no events.
struct SnapPickerView: View {
    let area: CGRect
    let selected: CGRect?
    let selectedTile: Int?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(SnapLayout.all.enumerated()), id: \.element.id) { index, layout in
                let tile = SnapPicker.tileFrame(index, in: area)
                ForEach(Array(layout.zones.enumerated()), id: \.offset) { place, zone in
                    let frame = SnapPicker.zoneFrame(zone, in: tile).insetBy(dx: 1.5, dy: 1.5)
                    let isSelected = index == selectedTile && zone == selected
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? Color.islandAccent : .white.opacity(index == selectedTile ? 0.26 : 0.16))
                        .frame(width: frame.width, height: frame.height)
                        .accessibilityElement()
                        .accessibilityLabel("\(layout.id.capitalized), part \(place + 1) of \(layout.zones.count)")
                        .accessibilityIdentifier("snap.\(layout.id).\(place)")
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.1), value: selected)
    }
}

private struct SnapGhost: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.islandAccent.opacity(0.22))
            .strokeBorder(Color.islandAccent.opacity(0.8), lineWidth: 2)
            .padding(6)
    }
}

/// Ghost of where the window will land.
@MainActor
final class SnapPreview {
    private var panel: NSPanel?

    func show(_ frame: CGRect) {
        let panel = self.panel ?? {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.isOpaque = false
            p.backgroundColor = .clear
            p.ignoresMouseEvents = true
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.contentView = NSHostingView(rootView: SnapGhost())
            return p
        }()
        self.panel = panel
        if panel.frame != frame { panel.setFrame(frame, display: true, animate: false) }
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }
}
