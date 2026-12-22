import AppKit
import SwiftUI

/// Shows a view on the macOS lock screen. EXPERIMENTAL: there is no public way to do this,
/// so it puts the window in its own window-server space above the lock screen's, using
/// private calls looked up at run time. If any is missing, it reports unavailable.
@MainActor
public final class LockScreenWindow {
    private typealias Connection = @convention(c) () -> Int32
    private typealias CreateSpace = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let addWindows: AddWindows
    private var panel: NSPanel?

    public init?() {
        #if APP_STORE
        return nil
        #else
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }
        guard let connect = symbol("SLSMainConnectionID", Connection.self),
              let create = symbol("SLSSpaceCreate", CreateSpace.self),
              let setLevel = symbol("SLSSpaceSetAbsoluteLevel", SetLevel.self),
              let show = symbol("SLSShowSpaces", ShowSpaces.self),
              let add = symbol("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self) else { return nil }
        connection = connect()
        space = create(connection, 1, 0)
        guard space != 0 else { return nil }
        addWindows = add
        _ = setLevel(connection, space, 400) // the lock screen sits at 300
        _ = show(connection, [space] as CFArray)
        #endif
    }

    public func show(_ view: some View, size: CGSize) {
        guard let screen = NSScreen.screens.first else { return }
        let panel = self.panel ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.panel = panel
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: view)
        // Below the clock, above the password field.
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.36,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        _ = addWindows(connection, space, [panel.windowNumber] as CFArray, 7)
    }

    public func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }
}
