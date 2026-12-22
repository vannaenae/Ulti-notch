import AppKit
import Modules
import NotchModuleKit
import NotchShell
import Observation
import Services
import SwiftUI

/// Composition root: the only place that knows every service and module.
@MainActor
@Observable
final class AppModel {
    let registrations: [ModuleRegistration] = [
        MediaModule.registration,
        CalendarModule.registration,
        ShelfModule.registration,
        ClipboardModule.registration,
        TimerModule.registration,
        MirrorModule.registration,
        HUDModule.registration,
        BatteryModule.registration,
    ]
    private(set) var enabled: Set<ModuleID> = []
    /// Switched on but waiting for the user to allow Accessibility.
    private(set) var isWaitingForAccessibility = false
    let preferences = IslandPreferences()
    @ObservationIgnored let host: ModuleHost
    @ObservationIgnored let content = IslandContent()
    @ObservationIgnored private(set) lazy var windows = AppWindows(model: self)
    @ObservationIgnored private var displays: DisplayManager?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var accessibilityTask: Task<Void, Never>?

    init() {
        let services = ServiceRegistry()
        services.register(PowerService.key) { PowerService() }
        services.register(NowPlayingService.key) { NowPlayingService() }
        services.register(ShelfStore.key) { ShelfStore() }
        services.register(ClipboardService.key) { ClipboardService() }
        services.register(CalendarService.key) { CalendarService() }
        services.register(HUDService.key) { HUDService() }
        host = ModuleHost(services: services)
        for registration in registrations {
            // First-party descriptors are validated by unit tests; a failure here is a programmer error.
            do { try host.register(registration) } catch { assertionFailure("\(error)") }
        }
        host.onResolutionChange = { [weak self] in self?.resolutionChanged($0) }
        content.compactView = { [weak self] activity, side in
            (self?.host.instance(of: activity.id.module) as? any NotchModule)?.compactView(for: activity, side: side)
        }
        content.openSettings = { [weak self] in self?.windows.showSettings() }
        preferences.onChange = { [weak self] in self?.displays?.preferencesChanged() }
    }

    var descriptors: [ModuleDescriptor] { registrations.map(\.descriptor) }

    func start() async {
        displays = DisplayManager(content: content, preferences: preferences)
        for descriptor in descriptors where isOnInSettings(descriptor) {
            await apply(true, descriptor.id)
        }
        if !UserDefaults.standard.bool(forKey: "welcomeShown") { windows.showWelcome() }
    }

    func openIsland() { displays?.open() }

    /// What the switch shows: on also while waiting for a permission.
    func isOn(_ id: ModuleID) -> Bool {
        enabled.contains(id) || (id == HUDModule.descriptor.id && isWaitingForAccessibility)
    }

    func setEnabled(_ on: Bool, _ id: ModuleID) async {
        UserDefaults.standard.set(on, forKey: Self.key(id))
        await apply(on, id)
        guard id == HUDModule.descriptor.id else { return }
        accessibilityTask?.cancel()
        isWaitingForAccessibility = on && !enabled.contains(id)
        if isWaitingForAccessibility {
            HUDService.requestTrust()
            waitForAccessibility(id)
        }
    }

    /// macOS sends no notification when Accessibility is granted, so check once a second
    /// for a few minutes, only while the user is in the middle of granting it.
    private func waitForAccessibility(_ id: ModuleID) {
        accessibilityTask = Task { [weak self] in
            for _ in 0..<300 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if HUDService.isTrusted {
                    await self?.apply(true, id)
                    break
                }
            }
            self?.isWaitingForAccessibility = false
        }
    }

    private func apply(_ on: Bool, _ id: ModuleID) async {
        try? await host.setEnabled(on, for: id)
        enabled = host.activeModules
        rebuildPages()
    }

    private func module<M: NotchModule>(_ type: M.Type, _ id: ModuleID) -> M? { host.instance(of: id) as? M }

    private func rebuildPages() {
        var pages: [ModulePage] = []
        let media = module(MediaModule.self, MediaModule.descriptor.id)
        let calendar = module(CalendarModule.self, CalendarModule.descriptor.id)
        if media != nil || calendar != nil {
            pages.append(ModulePage(id: "app.ultinotch.home", title: "Home", symbol: "house.fill",
                                    view: AnyView(HomeView(media: media, calendar: calendar))))
        }
        for descriptor in descriptors {
            guard let module = host.instance(of: descriptor.id) as? any NotchModule, let view = module.expandedView() else { continue }
            pages.append(ModulePage(id: descriptor.id, title: descriptor.name, symbol: descriptor.symbolName, view: view,
                                    scrollsSideways: [ShelfModule.descriptor.id, ClipboardModule.descriptor.id].contains(descriptor.id)))
        }
        content.pages = pages
        content.status = module(BatteryModule.self, BatteryModule.descriptor.id)?.headerView()

        // Files dropped on the island go to the File Tray, when it's on.
        if let shelf = module(ShelfModule.self, ShelfModule.descriptor.id) {
            content.onFileDrop = { [weak shelf] in shelf?.add($0) }
            content.dropPageID = ShelfModule.descriptor.id
        } else {
            content.onFileDrop = nil
            content.dropPageID = nil
        }
    }

    private func isOnInSettings(_ descriptor: ModuleDescriptor) -> Bool {
        UserDefaults.standard.object(forKey: Self.key(descriptor.id)) as? Bool ?? descriptor.enabledByDefault
    }

    private static func key(_ id: ModuleID) -> String { "module.\(id.rawValue).enabled" }

    private func resolutionChanged(_ resolution: ActivityResolution) {
        content.resolution = resolution
        displays?.resolutionChanged()
        refreshTask?.cancel()
        guard let next = resolution.nextChange else { return }
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.host.refresh()
        }
    }
}
