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
        AgentsModule.registration,
        GranolaModule.registration,
        NoteModule.registration,
        RemindersModule.registration,
        TimerModule.registration,
        ControlsModule.registration,
        MirrorModule.registration,
        HUDModule.registration,
        WindowSnapModule.registration,
        LockScreenModule.registration,
        HeadphonesModule.registration,
        DownloadsModule.registration,
        MicModule.registration,
        BatteryModule.registration,
        PrompterModule.registration,
        TypewriterModule.registration,
        PartyModule.registration,
    ].filter { !Edition.isAppStore || !AppModel.notInAppStore.contains($0.descriptor.id) }

    /// The sandbox or App Review rules out all but Granola, which waits for a demo account to
    /// give the reviewer.
    private static let notInAppStore: Set<ModuleID> = [
        AgentsModule.descriptor.id, GranolaModule.descriptor.id, HUDModule.descriptor.id,
        WindowSnapModule.descriptor.id, LockScreenModule.descriptor.id,
    ]
    private(set) var enabled: Set<ModuleID> = []
    /// Switched on but waiting for the user to allow Accessibility.
    private(set) var waiting: Set<ModuleID> = [] {
        didSet {
            connectDragAndLock()
            shortcuts.apply()
        }
    }
    /// `-demoTab shortcuts` picks one at launch, for screenshots.
    var settingsPage: String? = UserDefaults.standard.string(forKey: "demoTab") ?? "general"
    let preferences = IslandPreferences()
    let shortcuts = ShortcutStore()
    @ObservationIgnored let updater = Updater()
    @ObservationIgnored let host: ModuleHost
    @ObservationIgnored let content = IslandContent()
    @ObservationIgnored private(set) lazy var windows = AppWindows(model: self)
    @ObservationIgnored private(set) var displays: DisplayManager?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var accessibilityTask: Task<Void, Never>?
    @ObservationIgnored private let dragWatcher = WindowService()

    init() {
        #if APP_STORE
        precondition(Edition.isAppStore, "Build with APP_STORE=1, or the package comes out as the other edition")
        #endif
        let services = ServiceRegistry()
        services.register(PowerService.key) { PowerService() }
        services.register(NowPlayingService.key) { NowPlayingService() }
        if !Edition.isAppStore { services.register(SpotifyService.key) { SpotifyService() } }
        services.register(ShelfStore.key) { ShelfStore() }
        services.register(ClipboardService.key) { ClipboardService() }
        services.register(CalendarService.key) { CalendarService() }
        services.register(RemindersService.key) { RemindersService() }
        services.register(HUDService.key) { HUDService() }
        services.register(WindowService.key) { WindowService() }
        services.register(HeadphonesService.key) { HeadphonesService() }
        services.register(DownloadService.key) { DownloadService() }
        services.register(MicService.key) { MicService() }
        services.register(GranolaService.key) { GranolaService() }
        services.register(AgentService.key) { AgentService() }
        host = ModuleHost(services: services)
        for registration in registrations {
            // A programmer error, the same on every Mac. Quitting shows it in CI; carrying on would only leave the feature out.
            do { try host.register(registration) } catch { preconditionFailure("\(error)") }
        }
        host.onResolutionChange = { [weak self] in self?.resolutionChanged($0) }
        content.compactView = { [weak self] activity, side in
            (self?.host.instance(of: activity.id.module) as? any NotchModule)?.compactView(for: activity, side: side)
        }
        content.alarmAnswered = { [weak self] in self?.host.withdraw($0) }
        content.openSettings = { [weak self] in self?.windows.showSettings() }
        content.urgentPage = { [weak self] in
            if self?.module(AgentsModule.self, AgentsModule.descriptor.id)?.needsAnswer == true { return AgentsModule.descriptor.id }
            return self?.module(TimerModule.self, TimerModule.descriptor.id)?.needsAnswer() == true ? TimerModule.descriptor.id : nil
        }
        shortcuts.perform = { [weak self] in self?.perform($0) }
        shortcuts.isAvailable = { [weak self] in self?.isAvailable($0) ?? false }
        shortcuts.openPage = { [weak self] index in
            guard let self, content.tabs.indices.contains(index) else { return }
            displays?.toggle(page: content.tabs[index].id)
        }
        preferences.onTabsChange = { [weak self] in self?.rebuildPages() }
        preferences.onChange = { [weak self] in self?.displays?.preferencesChanged() }
    }

    var descriptors: [ModuleDescriptor] { registrations.map(\.descriptor) }

    func start() async {
        displays = DisplayManager(content: content, preferences: preferences)
        for descriptor in descriptors where isOnInSettings(descriptor) {
            await apply(true, descriptor.id)
            if needsAccessibility(descriptor.id), !enabled.contains(descriptor.id) { waiting.insert(descriptor.id) }
        }
        shortcuts.apply()
        waitForAccessibility()
        if !UserDefaults.standard.bool(forKey: "onboarded") { windows.showWelcome() }
        // A new version says it's here: a closed notch looks like nothing happened.
        else if let last = UserDefaults.standard.string(forKey: "lastVersion"), last != Self.version {
            // Without a Developer ID, macOS ties the permission to one build: after an update System
            // Settings still shows it switched on, but it isn't. Clear that and ask again.
            if let lost = waiting.first {
                settingsPage = lost.rawValue
                HUDService.askForTrustAgain()
            }
            windows.showSettings()
        }
        UserDefaults.standard.set(Self.version, forKey: "lastVersion")
    }

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    /// The running feature, for buttons on its settings page.
    func instance(_ id: ModuleID) -> AnyObject? { enabled.contains(id) ? host.instance(of: id) : nil }

    /// What the welcome guide ends with.
    var firstThings: [FirstThing] {
        var ready = Set<FirstThing.Ready>()
        let on: [(ModuleID, FirstThing.Ready)] = [(MediaModule.descriptor.id, .music), (ShelfModule.descriptor.id, .tray), (WindowSnapModule.descriptor.id, .snap),
                                                  (TimerModule.descriptor.id, .timer), (ControlsModule.descriptor.id, .controls), (NoteModule.descriptor.id, .note)]
        for (id, thing) in on where enabled.contains(id) { ready.insert(thing) }
        if module(CalendarModule.self, CalendarModule.descriptor.id)?.hasAccess == true { ready.insert(.calendar) }
        if module(AgentsModule.self, AgentsModule.descriptor.id)?.isConnected == true { ready.insert(.agents) }
        return FirstThing.pick(ready, palette: shortcuts.shortcuts[.palette]?.label)
    }

    func openIsland() { displays?.open() }

    /// What the switch shows: on also while waiting for a permission.
    func isOn(_ id: ModuleID) -> Bool {
        enabled.contains(id) || waiting.contains(id)
    }

    func setEnabled(_ on: Bool, _ id: ModuleID) async {
        UserDefaults.standard.set(on, forKey: Self.key(id))
        await apply(on, id)
        shortcuts.apply()
        waiting.remove(id)
        guard on, needsAccessibility(id), !enabled.contains(id) else { return }
        waiting.insert(id)
        HUDService.requestTrust()
        waitForAccessibility()
    }

    private func needsAccessibility(_ id: ModuleID) -> Bool {
        descriptors.first { $0.id == id }?.permissions.contains { $0.kind == .accessibility && $0.isRequired } ?? false
    }

    /// macOS sends no notification when Accessibility is granted, so check: every second for a few
    /// minutes, while the user is likely granting it, then now and again. Stops when nothing waits.
    private func waitForAccessibility() {
        accessibilityTask?.cancel()
        accessibilityTask = Task { [weak self] in
            var checks = 0
            while self?.waiting.isEmpty == false {
                try? await Task.sleep(for: .seconds(checks < 300 ? 1 : 15), tolerance: .seconds(checks < 300 ? 0.3 : 10))
                guard !Task.isCancelled else { return }
                checks += 1
                guard HUDService.isTrusted else { continue }
                for id in self?.waiting ?? [] { await self?.apply(true, id) }
                self?.waiting = []
            }
        }
    }

    private func apply(_ on: Bool, _ id: ModuleID) async {
        try? await host.setEnabled(on, for: id)
        enabled = host.activeModules
        rebuildPages()
        connectDragAndLock()
    }

    private func module<M: NotchModule>(_ type: M.Type, _ id: ModuleID) -> M? { host.instance(of: id) as? M }

    private func rebuildPages() {
        var pages: [ModulePage] = []
        let media = module(MediaModule.self, MediaModule.descriptor.id)
        let calendar = module(CalendarModule.self, CalendarModule.descriptor.id)
        media?.openSettings = { [weak self] in
            self?.showSettings(for: MediaModule.descriptor.id)
        }
        module(ControlsModule.self, ControlsModule.descriptor.id)?.openSettings = { [weak self] in
            self?.showSettings(for: ControlsModule.descriptor.id)
        }
        if media != nil || calendar != nil {
            pages.append(ModulePage(id: "app.ultinotch.home", title: "Home", symbol: "house.fill",
                                    view: AnyView(HomeView(media: media, calendar: calendar))))
        }
        for descriptor in descriptors {
            guard let module = host.instance(of: descriptor.id) as? any NotchModule, let view = module.expandedView() else { continue }
            pages.append(ModulePage(id: descriptor.id, title: descriptor.name, symbol: descriptor.symbolName, view: view,
                                    scrollsSideways: [ShelfModule.descriptor.id, ClipboardModule.descriptor.id, ControlsModule.descriptor.id].contains(descriptor.id)))
        }
        // One page for both, and last, so ⌃⌥1 to ⌃⌥5 open what they did before.
        let note = module(NoteModule.self, NoteModule.descriptor.id)
        let reminders = module(RemindersModule.self, RemindersModule.descriptor.id)
        note?.openPage = { [weak self] in self?.displays?.toggle(page: NoteModule.descriptor.id, types: true) }
        if note != nil || reminders != nil {
            let named = note == nil ? RemindersModule.descriptor : NoteModule.descriptor
            let hasBoth = note != nil && reminders != nil
            pages.append(ModulePage(id: NoteModule.descriptor.id, title: hasBoth ? "Notes & Reminders" : named.name,
                                    symbol: named.symbolName, view: AnyView(NotesView(note: note, reminders: reminders))))
        }
        content.pages = preferences.arranged(pages)
        connectExtras()
        let mic = module(MicModule.self, MicModule.descriptor.id)?.headerView()
        let battery = module(BatteryModule.self, BatteryModule.descriptor.id)?.headerView()
        content.status = AnyView(HStack(spacing: 2) { mic; battery })

        // Files dropped on the island go to the File Tray, when it's on.
        if let shelf = module(ShelfModule.self, ShelfModule.descriptor.id) {
            content.onFileDrop = { [weak shelf] in shelf?.add($0) }
            content.dropPageID = ShelfModule.descriptor.id
            content.dropActions = [
                DropAction(id: "tray", title: "Tray", symbol: "tray.and.arrow.down.fill") { [weak shelf] in shelf?.add($0) },
                DropAction(id: "airdrop", title: "AirDrop", symbol: "airplayaudio") { FileActions.airDrop($0) },
                DropAction(id: "convert", title: "Convert", symbol: "arrow.triangle.2.circlepath") { [weak shelf] in shelf?.askToConvert($0) },
                DropAction(id: "zip", title: "Compress", symbol: "doc.zipper") { [weak shelf] in shelf?.compressAll($0) },
            ]
        } else {
            content.dropActions = []
            content.onFileDrop = nil
            content.dropPageID = nil
        }
    }

    /// The prompter, typewriter and party need to know about the others.
    private func connectExtras() {
        let prompter = module(PrompterModule.self, PrompterModule.descriptor.id)
        prompter?.openPage = { [weak self] in self?.displays?.open(page: PrompterModule.descriptor.id) }
        prompter?.onReading = { [weak self] isReading in
            self?.content.isFocused = isReading
            self?.host.hold(isReading)
            // What's still true, like a meeting that's near, didn't change, so it has to be looked at again to be announced.
            if !isReading { self?.displays?.resolutionChanged() }
        }
        content.heldPage = { [weak prompter] in prompter?.isRunning == true ? PrompterModule.descriptor.id : nil }

        let needsNobody: @MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return content.urgentPage?() == nil && module(AgentsModule.self, AgentsModule.descriptor.id)?.isWaitedFor != true
        }
        let typewriter = module(TypewriterModule.self, TypewriterModule.descriptor.id)
        typewriter?.mayShow = { [weak self] in needsNobody() && (self?.content.resolution.primary?.priority ?? .background) < .high }
        typewriter?.openSettings = { [weak self] in self?.showSettings(for: TypewriterModule.descriptor.id) }

        let party = module(PartyModule.self, PartyModule.descriptor.id)
        party?.throwConfetti = { [weak self] in self?.content.celebrate() }
        party?.mayShow = { [weak self] in self?.module(AgentsModule.self, AgentsModule.descriptor.id)?.isWaitedFor != true }
        module(TimerModule.self, TimerModule.descriptor.id)?.onFinish = { [weak party] in party?.celebrate(.timer) }
        module(AgentsModule.self, AgentsModule.descriptor.id)?.onDone = { [weak party] in party?.celebrate(.agent) }
    }

    /// Opens again once this copy has quit, so the two never run side by side.
    static func reopen() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; open \"$0\"", Bundle.main.bundlePath]
        do { try process.run() } catch { return NSSound.beep() }
        NSApp.terminate(nil)
    }

    func showSettings(for id: ModuleID) {
        settingsPage = id.rawValue
        windows.showSettings()
    }

    private func connectDragAndLock() {
        if let snap = module(WindowSnapModule.self, WindowSnapModule.descriptor.id) {
            content.isDraggingWindow = { [weak snap] in snap?.isDraggingWindow() ?? false }
            content.windowDragWillStart = { [weak snap] in snap?.dragWillStart() }
            content.snapWindow = { [weak snap] in snap?.snap(to: $0) }
        } else if waiting.contains(WindowSnapModule.descriptor.id) {
            // Seeing a drag needs no permission, only moving the window does. Offer the layouts
            // anyway and lead to the permission, rather than do nothing.
            content.isDraggingWindow = { [dragWatcher] in dragWatcher.isDraggingWindow() }
            content.windowDragWillStart = { [dragWatcher] in dragWatcher.reset() }
            content.snapWindow = { [weak self] _ in self?.showSettings(for: WindowSnapModule.descriptor.id) }
        } else {
            content.isDraggingWindow = nil
            content.windowDragWillStart = nil
            content.snapWindow = nil
        }
        module(LockScreenModule.self, LockScreenModule.descriptor.id)?.media = { [weak self] in
            self?.module(MediaModule.self, MediaModule.descriptor.id)
        }
    }

    /// Shows the lock screen card without locking, for screenshots.
    func demoLockScreen() { module(LockScreenModule.self, LockScreenModule.descriptor.id)?.show() }

    private func isOnInSettings(_ descriptor: ModuleDescriptor) -> Bool {
        // bool(forKey:) also understands launch arguments, which arrive as text.
        let key = Self.key(descriptor.id)
        return UserDefaults.standard.object(forKey: key) == nil ? descriptor.enabledByDefault : UserDefaults.standard.bool(forKey: key)
    }

    private static func key(_ id: ModuleID) -> String { "module.\(id.rawValue).enabled" }

    private func resolutionChanged(_ resolution: ActivityResolution) {
        content.resolution = resolution
        displays?.resolutionChanged()
        refreshTask?.cancel()
        guard let next = resolution.nextChange else { return }
        refreshTask = Task { [weak self] in
            // Again if the clock was set back meanwhile: looking too early changes nothing, and nothing would look later.
            repeat {
                try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
            } while next.timeIntervalSinceNow > 0
            self?.host.refresh()
        }
    }
}
