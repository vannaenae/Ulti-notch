import AppKit
import NotchModuleKit
import SwiftUI

extension DisplayGeometry {
    init(_ screen: NSScreen) {
        // `-demoNotch YES` pretends there's a camera, to test on Macs without one.
        if UserDefaults.standard.bool(forKey: "demoNotch") {
            let side = (screen.frame.width - 185) / 2
            self.init(frame: screen.frame, safeAreaTop: 32, auxiliaryTopLeftWidth: side, auxiliaryTopRightWidth: side, menuBarHeight: 32)
            return
        }
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        self.init(
            frame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeftWidth: screen.auxiliaryTopLeftArea?.width,
            auxiliaryTopRightWidth: screen.auxiliaryTopRightArea?.width,
            menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY,
            referenceNotchHeight: notched?.safeAreaInsets.top,
            referenceNotchWidth: notched.flatMap { s in
                guard let left = s.auxiliaryTopLeftArea?.width, let right = s.auxiliaryTopRightArea?.width else { return nil }
                return s.frame.width - left - right
            }
        )
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

/// One island on one display: panel, state machine, timers, input.
@MainActor
final class IslandController {
    private let panel: IslandPanel
    private let displayID: CGDirectDisplayID
    private let snapPreview = SnapPreview()
    private var isSnapping = false
    private let model: IslandModel
    private let content: IslandContent
    private let preferences: IslandPreferences
    private var machine = IslandStateMachine()
    private var timers: [IslandTimer: Task<Void, Never>] = [:]
    private var monitors: [Any] = []
    private var wasFullScreen = false
    /// Whether the pointer is on the island, or on the camera while hidden for a full-screen app.
    private var isInside = false
    private var hiddenHover: Task<Void, Never>?
    private var scroll = CGSize.zero
    private var scrollHandled = false
    /// Drag pasteboard version when the mouse went down; a change means a real drag began.
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private var isFileDragNear = false
    private var lastPage: ModuleID?
    private var isDropTargeted = false
    private var announcements = Announcements()
    private var sizePreview: Task<Void, Never>?
    private var menuObservers: [any NSObjectProtocol] = []
    /// A right-click menu reaches below the island, which must stay put while it's used.
    private var isMenuOpen = false
    /// An alarm is showing.
    private var isRinging = false
    private var typingStart: Task<Void, Never>?
    /// The keyboard is in a text field or the note. Both type through an NSTextView.
    private var isTyping: Bool { panel.isKeyWindow && panel.firstResponder is NSTextView }
    /// This one, not another display's.
    private var isHeldOpen: Bool { content.heldPage?().map { $0 == model.pageID } ?? false }
    private var isPaletteOpen: Bool { model.overlay == .palette && machine.state.isOpen }
    /// The island came out over a full-screen app for the palette and should hide again after.
    private let onClosed: () -> Void

    init(screen: NSScreen, content: IslandContent, preferences: IslandPreferences, onClosed: @escaping () -> Void) {
        self.onClosed = onClosed
        displayID = screen.displayID
        self.content = content
        self.preferences = preferences
        model = IslandModel(display: DisplayGeometry(screen), maxScale: IslandPreferences.sizes.upperBound)
        model.scale = preferences.size
        panel = IslandPanel(frame: model.windowFrame)
        panel.enlargement = model.scale

        let hosting = NSHostingView(rootView: IslandView(
            model: model,
            content: content,
            preferences: preferences,
            onTap: { [weak self] in self?.send(.clicked) },
            onDragTargetChanged: { [weak self] targeted in
                self?.isDropTargeted = targeted && !FilesDragView.isDragging
                self?.dragChanged()
            },
            onPaletteItem: { [weak self] item in
                self?.send(.escapePressed)
                item.run()
            }
        ))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        panel.contentView = hosting
        panel.orderFrontRegardless()
        preferencesChanged()
        installMonitors()
        resolutionChanged()
    }

    func update(screen: NSScreen) {
        model.display = DisplayGeometry(screen)
        panel.setFrame(model.windowFrame, display: true)
        panel.orderFrontRegardless()
    }

    func preferencesChanged() {
        machine.behavior.expandsOnHover = preferences.expandsOnHover
        machine.behavior.hoverIntentDelay = preferences.hoverDelay
        machine.behavior.collapseDelay = preferences.closeDelay
        machine.behavior.swipeGesturesEnabled = preferences.swipes
        if model.scale != preferences.size {
            model.scale = preferences.size
            panel.enlargement = model.scale
            previewSize()
        }
    }

    /// Opens while the size is being changed, so there's something to look at.
    private func previewSize() {
        guard !machine.isSuppressed, sizePreview != nil || !machine.state.isOpen else { return }
        if !machine.state.isOpen { show() }
        sizePreview?.cancel()
        sizePreview = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            sizePreview = nil
            if !isInside, !isPaletteOpen, !machine.isDragging { send(.escapePressed) }
        }
    }

    func resolutionChanged() {
        let primary = content.resolution.primary
        let wasRinging = isRinging
        isRinging = primary?.content.isAlarm == true
        if isRinging { setSuppressed(false) }
        // It may have come out over a full-screen app, and has to hide again.
        if wasRinging, !isRinging { onClosed() }
        send(.activityAvailabilityChanged(primary != nil))
        // Not counted as shown yet: it gets its turn after the prompter.
        if !content.isFocused, let primary, announcements.isNew(primary), primary.requestsPeek, let headline = primary.content.headline {
            // Something waiting for an answer shows even if the user wants no other names.
            let time = preferences.announcementTime
            machine.behavior.attentionDuration = if let typing = primary.content.typing { typing.duration(of: headline) + 2.5 } else { time > 0 ? (isRinging ? 10 : time) : primary.priority < .critical ? 0 : 2.5 }
            send(.activityRequestedAttention)
        }
    }

    /// Beside a camera there's a black strip to stay in, so the island shrinks into it.
    /// Without one it would cover the film, so it goes away until the top edge is touched.
    func setFullScreen(_ isFullScreen: Bool) {
        // Opened by the user over a full-screen app: leave it. It's hidden once closed, when this is checked again.
        let isLeftOpen = wasFullScreen && machine.state.isOpen
        wasFullScreen = isFullScreen
        let slim = isFullScreen && model.notch.kind == .hardware
        if model.isSlim != slim { model.isSlim = slim }
        let hides = isFullScreen && (!slim || preferences.hidesInFullScreen)
        if !(hides && (isLeftOpen || isRinging)) { setSuppressed(hides) }
    }

    private func setSuppressed(_ suppressed: Bool) {
        guard suppressed != machine.isSuppressed else { return }
        hiddenHover?.cancel()
        // Already there, for example after Escape: it has to leave and come back.
        // Unless it had just come back and was about to open.
        let wasOpening = timers[.hoverIntent] != nil
        isInside = suppressed && isOnCamera && !wasOpening
        if suppressed { panel.ignoresMouseEvents = true }
        send(.suppressionChanged(suppressed))
        if suppressed, wasOpening { pointerMoved() }
    }

    /// Opens on a given page. Used by the welcome guide and for screenshots.
    func open(page: ModuleID?) {
        if model.overlay == .palette { model.overlay = .none }
        // The pointer may have just left, but this was asked for.
        timers.removeValue(forKey: .collapseGrace)?.cancel()
        if !machine.state.isOpen { show() }
        if let page { model.pageID = page }
    }

    func collapse() { send(.escapePressed) }

    // MARK: Keyboard

    var hasKeyboard: Bool { panel.isKeyWindow }

    /// Opens a page ready for typing. The same shortcut again closes it.
    func toggle(page: ModuleID, types: Bool) {
        if machine.state.isOpen, !isPaletteOpen, model.pageID == page { return send(.escapePressed) }
        open(page: page)
        panel.makeKey()
        if types { startTyping() }
    }

    func togglePalette() {
        if isPaletteOpen { return send(.escapePressed) }
        model.overlay = .palette
        machine.behavior.collapsesOnPointerExit = false
        if !machine.state.isOpen { show() }
        panel.makeKey()
        startTyping()
    }

    /// The pages put the cursor in their field themselves, but SwiftUI ignores that once another program, like a
    /// window manager or a screen reader, has read what's in the notch. So make sure of it.
    private func startTyping() {
        typingStart?.cancel()
        typingStart = Task { [weak self] in
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, let self, self.machine.state.isOpen, self.panel.isKeyWindow, !self.isTyping else { return }
                if let view = self.panel.contentView, let field = Self.field(in: view) { self.panel.makeFirstResponder(field) }
            }
        }
    }

    /// The last one drawn, because a page that's going away can still be there.
    private static func field(in view: NSView) -> NSView? {
        guard !view.isHidden else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        if let text = view as? NSTextView, text.isEditable { return text }
        for child in view.subviews.reversed() {
            if let found = field(in: child) { return found }
        }
        return nil
    }

    private func show() {
        if machine.isSuppressed {
            isInside = false
            send(.suppressionChanged(false))
        }
        send(.shortcut(.toggleExpanded))
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        menuObservers.forEach(NotificationCenter.default.removeObserver)
        menuObservers = []
        timers.values.forEach { $0.cancel() }
        timers = [:]
        sizePreview?.cancel()
        hiddenHover?.cancel()
        typingStart?.cancel()
        snapPreview.hide()
        panel.orderOut(nil)
    }

    // MARK: State machine

    private func send(_ event: IslandEvent) {
        let wasOpen = machine.state.isOpen
        for effect in machine.handle(event) {
            switch effect {
            case .startTimer(let timer, let seconds):
                timers[timer]?.cancel()
                timers[timer] = Task { [weak self] in
                    // Somebody typing moves the pointer out of the way. Escape, or a click elsewhere, still closes it.
                    repeat { try? await Task.sleep(for: .seconds(seconds)) } while !Task.isCancelled && timer == .collapseGrace && (self?.isTyping == true || self?.isHeldOpen == true)
                    guard !Task.isCancelled else { return }
                    self?.send(.timerFired(timer))
                }
            case .cancelTimer(let timer):
                timers[timer]?.cancel()
                timers[timer] = nil
            }
        }
        let isOpen = machine.state.isOpen
        if model.state != machine.state { model.state = machine.state }
        if model.isAttention != machine.isAttentionPeek { model.isAttention = machine.isAttentionPeek }
        updateShake()

        if isOpen != wasOpen {
            if isOpen, isRinging, let alarm = content.resolution.primary { content.alarmAnswered?(alarm.id) }
            if isOpen, preferences.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            if isOpen, model.pageID == nil { model.pageID = content.urgentPage?() ?? (preferences.opensOnLastPage ? lastPage : nil) }
            if !isOpen {
                lastPage = model.pageID
                model.pageID = nil
                machine.behavior.collapsesOnPointerExit = true
                onClosed()
                // Keep the palette up while the island shrinks around it.
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard let self, !self.machine.state.isOpen, self.model.overlay == .palette else { return }
                    self.model.overlay = .none
                }
                if panel.isKeyWindow { returnKeyboard() }
            }
        }
    }

    /// An alarm shakes the island from side to side until it's opened. macOS plays this by itself, like the sound bars.
    private func updateShake() {
        let shakes = isRinging && machine.state == .peek && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard let layer = panel.contentView?.layer, shakes != (layer.animation(forKey: "alarm") != nil) else { return }
        guard shakes else { return layer.removeAnimation(forKey: "alarm") }
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -12, 12, -12, 12, -6, 6, 0]
        shake.duration = 0.8
        // Longer than the shake, for a rest in between.
        let ring = CAAnimationGroup()
        ring.animations = [shake]
        ring.duration = 1.4
        ring.repeatCount = .infinity
        layer.add(ring, forKey: "alarm")
    }

    /// Clipboard search took the keyboard; hand it back or the user's typing goes nowhere.
    /// AppKit only does that for a window leaving the screen, so blink out once closed.
    private func returnKeyboard() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !self.machine.state.isOpen, self.panel.isKeyWindow else { return }
            self.panel.orderOut(nil)
            self.panel.orderFrontRegardless()
        }
    }

    // MARK: Input

    private func installMonitors() {
        // Global monitors for mouse events need no permission. ponytail: wakes on every
        // mouse move (a rect check); idle cost is zero while the mouse is still.
        func onGlobal(_ mask: NSEvent.EventTypeMask, _ action: @escaping @MainActor (IslandController) -> Void) {
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
            if let monitor { monitors.append(monitor) }
        }
        onGlobal(.mouseMoved) { $0.pointerMoved() }
        onGlobal(.leftMouseDragged) {
            $0.fileDragMoved()
            $0.windowDragMoved()
        }
        onGlobal(.leftMouseUp) {
            $0.fileDragEnded()
            $0.windowDragEnded()
        }
        onGlobal(.leftMouseDown) {
            $0.dragBaseline = NSPasteboard(name: .drag).changeCount
            $0.content.windowDragWillStart?()
            if $0.machine.isSuppressed { $0.bringOut() } else if !$0.isHeldOpen { $0.send(.clickedOutside) }
        }

        let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .scrollWheel, .keyDown]) { [weak self] event in
            let type = event.type
            let isScroll = type == .scrollWheel
            let dx = isScroll ? event.scrollingDeltaX : 0
            let dy = isScroll ? (event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY) : 0
            let began = isScroll && event.phase.contains(.began)
            // A wheel counts in lines, and a slow click is only a fraction of one.
            let raw = isScroll ? event.scrollingDeltaY : 0
            let points = !isScroll || event.hasPreciseScrollingDeltas ? raw : raw.sign == .minus ? min(raw, -1) * 30 : max(raw, 1) * 30
            let isVertical = abs(dy) > abs(dx)
            let isEscape = type == .keyDown && event.keyCode == 53
            let wasUsed = MainActor.assumeIsolated {
                guard let self else { return false }
                if type != .keyDown { self.pointerMoved() }
                if isScroll, self.isInside { self.scrolled(dx: dx, dy: dy, began: began) }
                // A text view would answer Escape too, with a list of words to finish with.
                let endsTyping = isEscape && self.isTyping
                if isEscape { self.send(.escapePressed) }
                return endsTyping || isVertical && self.slideCards(by: points)
            }
            return wasUsed ? nil : event
        }
        if let local { monitors.append(local) }

        menuObservers = [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)].map { name, isOpen in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isMenuOpen = isOpen
                    if !isOpen { self?.pointerMoved() }
                }
            }
        }
    }

    /// Areas reach past the top edge so slamming the pointer into it counts. With a display above,
    /// that strip is part of the other one. The edge itself belongs to this one.
    private func isPointer(in area: CGRect) -> Bool {
        let mouse = NSEvent.mouseLocation
        return area.contains(mouse) && NSMouseInRect(mouse, model.display.frame, false)
    }

    /// Without a camera only the very edge of the screen counts: the rest is the film.
    private var isOnCamera: Bool {
        var notch = model.notch.rect
        if model.notch.kind != .hardware {
            notch.origin.y = notch.maxY - 2
            notch.size.height = 2
        }
        notch.size.height += 10
        return isPointer(in: notch)
    }

    /// Hidden for a full-screen app, but the camera, or the top edge, is still there to point at or click.
    /// It comes out, and hides again once closed.
    private func bringOut() {
        guard machine.isSuppressed, isOnCamera else { return }
        show()
        // So that moving away closes it.
        pointerMoved()
    }

    private func pointerMovedWhileHidden() {
        let inside = isOnCamera
        guard inside != isInside else { return }
        isInside = inside
        hiddenHover?.cancel()
        guard inside, preferences.expandsOnHover else { return }
        // Browser tabs reach the edge of a screen without a camera, so be surer there.
        let delay = model.notch.kind == .hardware ? preferences.hoverDelay : max(preferences.hoverDelay, 0.3)
        hiddenHover = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.bringOut() }
        }
    }

    private func pointerMoved() {
        guard !isMenuOpen else { return }
        // Clicks belong to the app underneath.
        if machine.isSuppressed { return pointerMovedWhileHidden() }
        var area = model.islandFrame(for: content).insetBy(dx: -4, dy: -4)
        area.size.height += 10
        let inside = isPointer(in: area)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        guard inside != isInside else { return }
        isInside = inside
        send(inside ? .pointerEntered : .pointerExited)
    }

    /// Opens the tray as a dragged file nears the notch, before it's over our window. Hidden for
    /// a full-screen app, it comes out for the file and hides again once closed.
    private func fileDragMoved() {
        guard content.onFileDrop != nil, !FilesDragView.isDragging else { return }
        let near = isPointer(in: model.islandFrame(for: content).insetBy(dx: -90, dy: -70))
        guard near != isFileDragNear else { return updateDropTile() }
        // Last, because it asks another process and this runs for every drag anywhere.
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != dragBaseline, pasteboard.types?.contains(.fileURL) == true else { return }
        isFileDragNear = near
        if near, machine.isSuppressed { send(.suppressionChanged(false)) }
        dragChanged()
    }

    /// Lights up the tile a file would land on.
    private func updateDropTile() {
        let tile = model.overlay == .drop ? model.dropTile(at: NSEvent.mouseLocation, for: content) : nil
        if model.dropTile != tile { model.dropTile = tile }
    }

    private func fileDragEnded() {
        dragBaseline = NSPasteboard(name: .drag).changeCount
        guard isFileDragNear else { return }
        isFileDragNear = false
        // The drop itself lands just after the button is released.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.dragChanged()
        }
    }

    /// Offers window layouts while a window is held under the notch.
    private func windowDragMoved() {
        // Asked from the start of the drag, not only near the notch: see `WindowDragDetector`.
        // While hidden there are no layouts to see, so none are offered.
        guard let isDraggingWindow = content.isDraggingWindow, isSnapping || isDraggingWindow() && !machine.isSuppressed, !isFileDragNear else { return }
        let mouse = NSEvent.mouseLocation
        let frame = model.islandFrame(for: content)
        let near = isPointer(in: frame.insetBy(dx: isSnapping ? -40 : -90, dy: isSnapping ? -40 : -70))
        guard near else {
            if isSnapping { endSnapping() }
            return
        }
        if !isSnapping {
            isSnapping = true
            model.overlay = .snap
            send(.dragEntered)
        }
        let point = CGPoint(x: (mouse.x - frame.minX) / model.scale, y: (frame.maxY - mouse.y) / model.scale)
        let area = model.snapArea(islandSize: frame.size)
        let zone = SnapPicker.zone(at: point, in: area)
        model.snapZone = zone
        model.snapTile = zone == nil ? nil : SnapLayout.all.indices.first {
            SnapPicker.tileFrame($0, in: area).insetBy(dx: -6, dy: -12).contains(point)
        }
        if let zone, let screen = NSScreen.screens.first(where: { $0.displayID == displayID }) {
            snapPreview.show(snappedFrame(zone: zone, usable: screen.visibleFrame))
        } else {
            snapPreview.hide()
        }
    }

    private func windowDragEnded() {
        guard isSnapping else { return }
        if let zone = model.snapZone, let screen = NSScreen.screens.first(where: { $0.displayID == displayID }) {
            content.snapWindow?(snappedFrame(zone: zone, usable: screen.visibleFrame))
        }
        endSnapping()
    }

    private func endSnapping() {
        isSnapping = false
        model.snapZone = nil
        model.snapTile = nil
        snapPreview.hide()
        send(.dragExited)
        // Close straight away; keep the pictures up while it shrinks.
        send(.escapePressed)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if self?.isSnapping == false, self?.isFileDragNear == false { self?.model.overlay = .none }
        }
    }

    private func dragChanged() {
        let active = isFileDragNear || isDropTargeted
        if !isSnapping { model.overlay = active && !content.dropActions.isEmpty ? .drop : .none }
        if active { panel.ignoresMouseEvents = false }
        if active, let page = content.dropPageID { model.pageID = page }
        withAnimation(.easeOut(duration: 0.15)) { model.isDropTarget = isDropTargeted && content.onFileDrop != nil }
        // No mouse-moved events arrive during a drag. Catch up, or the island thinks the pointer
        // is elsewhere and closes on whoever just dropped something.
        if !active { pointerMoved() }
        if active != machine.isDragging { send(active ? .dragEntered : .dragExited) }
        updateDropTile()
    }

    /// Two-finger swipes over the island. dy > 0 means fingers moved down.
    private func scrolled(dx: CGFloat, dy: CGFloat, began: Bool) {
        if began {
            scroll = .zero
            scrollHandled = false
        }
        guard !scrollHandled else { return }
        scroll.width += dx
        scroll.height += dy
        let threshold: CGFloat = 30
        if abs(scroll.height) > threshold, abs(scroll.height) > abs(scroll.width) {
            scrollHandled = true
            // Inside an open page, vertical scrolling belongs to its list.
            if !machine.state.isOpen || isOverHeader { send(scroll.height > 0 ? .swipedDown : .swipedUp) }
        } else if abs(scroll.width) > threshold, machine.state.isOpen, !isPaletteOpen, preferences.swipes, let page = content.page(model.pageID) {
            scrollHandled = true
            guard isOverHeader || !page.scrollsSideways, let index = content.tabs.firstIndex(where: { $0.id == page.id }) else { return }
            let next = index + (scroll.width < 0 ? 1 : -1)
            if content.tabs.indices.contains(next) { model.pageID = content.tabs[next].id }
        }
    }

    /// Cards lie in a row, but a wheel only turns up and down and fingers prefer it too.
    private func slideCards(by points: CGFloat) -> Bool {
        guard isInside, machine.state.isOpen, model.overlay == .none, !isOverHeader,
              let page = content.page(model.pageID), page.scrollsSideways,
              let list = panel.contentView.flatMap(Self.wideList), let row = list.documentView else { return false }
        let clip = list.contentView
        let end = max(0, row.frame.width - clip.bounds.width)
        clip.scroll(to: CGPoint(x: min(max(0, clip.bounds.minX - points), end), y: clip.bounds.minY))
        list.reflectScrolledClipView(clip)
        return true
    }

    /// The scroll view on the page whose content is wider than it is.
    private static func wideList(in view: NSView) -> NSScrollView? {
        if let list = view as? NSScrollView, let row = list.documentView, row.frame.width > list.contentView.bounds.width + 1 { return list }
        for child in view.subviews { if let found = wideList(in: child) { return found } }
        return nil
    }

    private var isOverHeader: Bool {
        NSEvent.mouseLocation.y > model.notch.rect.minY
    }
}
