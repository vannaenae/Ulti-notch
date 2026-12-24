import AppKit

/// Borderless, non-activating panel that sits above the menu bar on every Space.
final class IslandPanel: NSPanel {
    convenience init(frame: CGRect) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Order matters: isFloatingPanel resets the level, which put the island under the menu bar.
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        // Becomes key only when a text field needs typing (clipboard search); clicks on
        // buttons never take focus from the frontmost app.
        becomesKeyOnlyIfNeeded = true
    }

    /// Without this, AppKit pushes the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Content that gets enlarged is drawn with this many times the pixels, or its text would blur.
    var enlargement: CGFloat = 1 {
        didSet {
            guard enlargement != oldValue else { return }
            func redraw(_ view: NSView) {
                view.viewDidChangeBackingProperties()
                view.subviews.forEach(redraw)
            }
            if let contentView { redraw(contentView) }
        }
    }

    override var backingScaleFactor: CGFloat { super.backingScaleFactor * max(1, enlargement) }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
