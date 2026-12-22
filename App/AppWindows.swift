import AppKit
import SwiftUI

/// Settings and Welcome windows. Plain AppKit windows, because the island opens them from
/// outside any SwiftUI scene and the app has no Dock icon to bring them forward.
@MainActor
final class AppWindows {
    private unowned let model: AppModel
    private var settings: NSWindow?
    private var welcome: NSWindow?

    init(model: AppModel) { self.model = model }

    func showSettings() {
        let window = settings ?? make("Ulti Notch Settings", SettingsView(model: model))
        settings = window
        present(window)
    }

    func showWelcome() {
        UserDefaults.standard.set(true, forKey: "welcomeShown")
        let window = welcome ?? make("Welcome", WelcomeView(model: model) { [weak self] in self?.welcome?.close() })
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        welcome = window
        present(window)
    }

    private func make(_ title: String, _ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        // Size it to the content first, or it centres an empty window.
        window.layoutIfNeeded()
        window.setContentSize(window.contentViewController?.view.fittingSize ?? window.frame.size)
        window.center()
        return window
    }

    private func present(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
