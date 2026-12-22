import AppKit
import SwiftUI

@main
struct UltiNotchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Ulti Notch", systemImage: "capsule.fill") {
            Button("Open Island") { delegate.model.openIsland() }
            Button("Command Palette") { delegate.model.togglePalette() }
            Button("Settings…") { delegate.model.windows.showSettings() }.keyboardShortcut(",")
            Button("Welcome Guide") { delegate.model.windows.showWelcome() }
            if delegate.model.updater.isAvailable {
                Button("Check for Updates…") { delegate.model.updater.checkNow() }
            }
            Divider()
            Button("Quit Ulti Notch") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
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
