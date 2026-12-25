import AppKit
import NotchModuleKit
import SwiftUI

@main
struct UltiNotchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Never shown: the windows are AppKit's, see AppWindows. An app must have a scene.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.model.windows.showSettings() }.keyboardShortcut(",")
                }
            }
    }
}

/// Not SwiftUI's MenuBarExtra: macOS quits an app whose only scene is one, once it's taken away.
@MainActor
final class MenuBarIcon: NSObject {
    static let key = "menuBar.shows"
    private let model: AppModel
    private var item: NSStatusItem?
    private var settings: SettingsObserver?

    init(model: AppModel) {
        self.model = model
        super.init()
        UserDefaults.standard.register(defaults: [Self.key: true])
        settings = SettingsObserver { [weak self] in self?.update() }
        update()
    }

    private func update() {
        guard UserDefaults.standard.bool(forKey: Self.key) != (item != nil) else { return }
        if let item {
            NSStatusBar.system.removeStatusItem(item)
            return self.item = nil
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(named: "MenuBarIcon")
        item.button?.setAccessibilityLabel("UltiNotch")
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add("Open Island", #selector(openIsland))
        add("Command Palette", #selector(openPalette))
        add("Settings…", #selector(openSettings), ",")
        add("Welcome Guide", #selector(openWelcome))
        if model.updater.isAvailable { add("Check for Updates…", #selector(checkForUpdates)) }
        menu.addItem(.separator())
        add("Quit UltiNotch", #selector(quit), "q")
        item.menu = menu
        self.item = item
    }

    @objc private func openIsland() { model.openIsland() }
    @objc private func openPalette() { model.togglePalette() }
    @objc private func openSettings() { model.windows.showSettings() }
    @objc private func openWelcome() { model.windows.showWelcome() }
    @objc private func checkForUpdates() { model.updater.checkNow() }
    @objc private func quit() { NSApp.terminate(nil) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var menuBarIcon: MenuBarIcon?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarIcon = MenuBarIcon(model: model)
        Task {
            await model.start()
            // `--args -demoOpen YES` opens the island at launch, for screenshots.
            if UserDefaults.standard.bool(forKey: "demoOpen") { model.openIsland() }
            if UserDefaults.standard.bool(forKey: "demoLockScreen") {
                try? await Task.sleep(for: .seconds(2))
                model.demoLockScreen()
            }
            if UserDefaults.standard.bool(forKey: "demoSettings") { model.windows.showSettings() }
        }
    }

    /// Opening the app again from Finder or Spotlight shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.windows.showSettings()
        return false
    }
}
