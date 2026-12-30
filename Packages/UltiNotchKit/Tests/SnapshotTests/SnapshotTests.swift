import AppKit
import SwiftUI
import Testing
@testable import Modules
@testable import NotchShell
@testable import Services
import NotchModuleKit

/// Draws the island in each state with sample data on a notched screen. Always checks that
/// something was drawn; also saves PNGs when SNAPSHOT_DIR is set, so a person can look.
@Suite("Snapshots", .serialized)
@MainActor
struct SnapshotTests {
    let display = DisplayGeometry(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32, auxiliaryTopLeftWidth: 663, auxiliaryTopRightWidth: 663)

    private func sampleArtwork() -> Data? {
        let image = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            NSGradient(colors: [.systemOrange, .systemPink, .systemPurple])?.draw(in: rect, angle: 60)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 90, dy: 90)).fill()
            return true
        }
        return image.tiffRepresentation
    }

    private func media(playing: Bool = true, from bundleID: String? = nil) -> MediaModule {
        let module = MediaModule()
        module.update(MediaTrack(title: "Midnight Drive", artist: "The Night Owls", album: "City Lights", isPlaying: playing,
                                 duration: 214, elapsed: 83, bundleID: bundleID, artwork: sampleArtwork()))
        return module
    }

    private func calendar() -> CalendarModule {
        let module = CalendarModule()
        let day = Calendar.current.startOfDay(for: Date())
        module.hasAccess = true
        module.revealsNames = true
        module.events = [
            AgendaEvent(id: "1", title: "Design review", start: day.addingTimeInterval(10.5 * 3600), end: day.addingTimeInterval(11 * 3600), joinURL: URL(string: "https://zoom.us/j/1"), color: [1, 0.5, 0.2]),
            AgendaEvent(id: "2", title: "Dinner with Sam", start: day.addingTimeInterval(19 * 3600), end: day.addingTimeInterval(21 * 3600), color: [0.4, 0.7, 1]),
        ]
        return module
    }

    private func snapshot(_ name: String, state: IslandState, activity: ActivityContent? = nil, page: ModulePage? = nil,
                          attention: Bool = false, overlay: IslandModel.Overlay = .none, showsLyrics: Bool = false, compact: MediaModule? = nil, style: IslandPreferences.Style = .black,
                          on other: DisplayGeometry? = nil, isSlim: Bool = false, size: Double = 1, moreTabs: [String] = [],
                          look: (IslandPreferences) -> Void = { _ in }, extra: (IslandContent) -> Void = { _ in }) async throws {
        let content = IslandContent()
        content.dropActions = [("Tray", "tray.and.arrow.down.fill"), ("AirDrop", "airplayaudio"), ("Convert", "arrow.triangle.2.circlepath"), ("Compress", "doc.zipper")]
            .map { DropAction(id: $0.0, title: $0.0, symbol: $0.1) { _ in } }
        content.palette = [("Open localhost:3000", "my-app · node", "network"), ("Tidy JSON on the clipboard", "", "curlybraces"), ("Start focus timer", "25 min", "brain.head.profile"), ("Mute or unmute the microphone", "", "mic.slash.fill")]
            .map { PaletteItem(id: $0.0, title: $0.0, detail: $0.1, symbol: $0.2) {} }
        let power = BatteryModule()
        content.status = power.headerView()
        let player = media()
        let savedLyrics = player.showsLyrics
        if showsLyrics {
            player.showsLyrics = true
            player.setLyrics([(70, "Headlights on the water"), (80, "Midnight drive, no destination"), (90, "Every street a new conversation"), (99, "Stay a while"), (105, "Stay a while")].map { LyricLine(time: $0.0, text: $0.1) })
        }
        defer { player.showsLyrics = savedLyrics }
        let home = ModulePage(id: "a.b.home", title: "Home", symbol: "house.fill", view: AnyView(HomeView(media: player, calendar: calendar())))
        content.pages = [home,
            ModulePage(id: ShelfModule.descriptor.id, title: "Tray", symbol: "tray.full", view: AnyView(ShelfView(module: ShelfModule()))),
            ModulePage(id: ClipboardModule.descriptor.id, title: "Clipboard", symbol: "doc.on.clipboard", view: AnyView(EmptyView())),
            ModulePage(id: TimerModule.descriptor.id, title: "Timer", symbol: "timer", view: AnyView(TimerView(module: TimerModule()))),
            ModulePage(id: MirrorModule.descriptor.id, title: "Mirror", symbol: "camera.fill", view: AnyView(EmptyView()))]
        content.pages += moreTabs.map { ModulePage(id: ModuleID(rawValue: "a.b.\($0)"), title: $0, symbol: $0, view: AnyView(EmptyView())) }
        if let page { #expect(content.pages.contains { $0.id == page.id }, "This page would not be shown") }
        if let page { content.pages = content.pages.map { $0.id == page.id ? page : $0 } }
        if let activity {
            content.resolution = ActivityResolution(primary: LiveActivity(id: .init(module: "a.b.c", key: "k"), priority: .normal, content: activity))
        }
        if let compact { content.compactView = { compact.compactView(for: $0, side: $1) } }

        let defaults = try #require(UserDefaults(suiteName: "snap-\(UUID().uuidString)"))
        let preferences = IslandPreferences(defaults: defaults)
        preferences.style = style
        look(preferences)
        extra(content)
        let model = IslandModel(display: other ?? display)
        model.isSlim = isSlim
        model.scale = size
        model.state = state
        model.isAttention = attention
        model.overlay = overlay
        if overlay == .snap {
            model.snapTile = 0
            model.snapZone = SnapLayout.all[0].zones[0]
        }
        model.pageID = page?.id
        let frame = model.windowFrame
        let view = ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.35, green: 0.55, blue: 0.85), Color(red: 0.75, green: 0.6, blue: 0.8)], startPoint: .top, endPoint: .bottom)
            Color.white.opacity(0.25).frame(height: 32)
            IslandView(model: model, content: content, preferences: preferences, onTap: {}, onDragTargetChanged: { _ in })
            // The camera housing, so misalignment is visible.
            UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10).fill(.black).frame(width: 186, height: 32).opacity(other == nil ? 1 : 0)
        }
        .frame(width: frame.width, height: frame.height)
        try await saveForWebsite(name, IslandView(model: model, content: content, preferences: preferences, onTap: {}, onDragTargetChanged: { _ in }), size: frame.size)

        let window = NSWindow(contentRect: CGRect(origin: .zero, size: frame.size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(700))
        hosting.layoutSubtreeIfNeeded()
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        #expect(rep.pixelsWide > 0)
        if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], let png = rep.representation(using: .png, properties: [:]) {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }

    /// The island alone, three times size on a clear background, for the website.
    private func saveForWebsite(_ name: String, _ view: some View, size: CGSize) async throws {
        guard let folder = ProcessInfo.processInfo.environment["WEBSITE_DIR"] else { return }
        let window = SharpWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(700))
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 3, pixelsHigh: Int(size.height) * 3, bitsPerSample: 8,
                                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    @Test func panelSitsAboveTheMenuBar() {
        #expect(IslandPanel(frame: CGRect(x: 0, y: 0, width: 10, height: 10)).level > .mainMenu)
    }

    @Test func playing() async throws {
        let m = media()
        try await snapshot("1-playing", state: .peek, activity: ActivityContent(leading: .artwork(key: ""), trailing: .equalizer(isPlaying: true), accessibilityLabel: ""), compact: m)
        try await snapshot("2-new-song", state: .peek, activity: ActivityContent(leading: .artwork(key: ""), trailing: .equalizer(isPlaying: true), accessibilityLabel: "", headline: "Midnight Drive – The Night Owls"), attention: true, compact: m)
    }

    @Test func smaller() async throws {
        let playing = ActivityContent(leading: .artwork(key: ""), trailing: .equalizer(isPlaying: true), accessibilityLabel: "")
        try await snapshot("H-full-screen", state: .peek, activity: playing, compact: media(), isSlim: true)
        try await snapshot("I-no-notch", state: .peek, activity: playing, compact: media(), on: DisplayGeometry(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), menuBarHeight: 30))
        let model = IslandModel(display: display)
        model.isSlim = true
        let closed = model.islandFrame(for: IslandContent())
        #expect(closed.maxY == display.frame.maxY && closed.height < display.safeAreaTop - 3)
    }

    @Test func openSizes() async throws {
        let sizes = IslandPreferences.sizes
        let plain = DisplayGeometry(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), menuBarHeight: 24)
        try await snapshot("S-smallest", state: .expanded, size: sizes.lowerBound)
        try await snapshot("S-smallest-all-tabs", state: .expanded, size: sizes.lowerBound, moreTabs: ["switch.2", "terminal.fill", "note.text", "arrow.down.circle.fill", "square.and.pencil"])
        try await snapshot("S-biggest", state: .expanded, size: sizes.upperBound)
        try await snapshot("S-biggest-panel", state: .panel, size: sizes.upperBound)
        try await snapshot("S-biggest-no-notch", state: .expanded, on: plain, size: sizes.upperBound)
        try await snapshot("S-biggest-drop", state: .expanded, overlay: .drop, size: sizes.upperBound)
        try await snapshot("S-biggest-snap", state: .expanded, overlay: .snap, size: sizes.upperBound)
        try await snapshot("S-biggest-palette", state: .expanded, overlay: .palette, size: sizes.upperBound)
    }

    @Test func openSizeIsRememberedAndKeptInRange() throws {
        let defaults = try #require(UserDefaults(suiteName: "size-\(UUID().uuidString)"))
        #expect(IslandPreferences(defaults: defaults).size == 1)
        IslandPreferences(defaults: defaults).size = 1.25
        #expect(IslandPreferences(defaults: defaults).size == 1.25)
        defaults.set(9.0, forKey: "island.size")
        #expect(IslandPreferences(defaults: defaults).size == IslandPreferences.sizes.upperBound)
    }

    /// The controller tests the mouse against these, so they have to match what's drawn.
    @Test func snapPicturesMatchTheMouseAtEverySize() {
        let model = IslandModel(display: display)
        model.state = .expanded
        for scale in [0.85, 1, 1.5] {
            model.scale = scale
            let size = model.islandFrame(for: IslandContent()).size
            let area = model.snapArea(islandSize: size)
            #expect(abs(area.minY * scale - model.headerHeight) < 0.001)
            #expect(abs(area.maxX * scale - size.width) < 0.001 && abs(area.maxY * scale - size.height) < 0.001)
            #expect(area.contains(SnapPicker.tileFrame(0, in: area)) && area.contains(SnapPicker.tileFrame(SnapLayout.all.count - 1, in: area)))
        }
    }

    /// The tile that lights up under a file is found from the pointer, so it has to match too.
    @Test func fileTilesMatchTheMouseAtEverySize() {
        let model = IslandModel(display: display), content = IslandContent()
        content.dropActions = ["a", "b", "c", "d"].map { DropAction(id: $0, title: $0, symbol: "tray") { _ in } }
        for scale in [0.85, 1, 1.5] {
            model.scale = scale
            model.state = .expanded
            let frame = model.islandFrame(for: content), y = frame.minY + 40 * scale
            for i in 0..<4 {
                #expect(model.dropTile(at: CGPoint(x: frame.minX + frame.width * (Double(i) * 2 + 1) / 8, y: y), for: content) == i)
            }
            #expect(model.dropTile(at: CGPoint(x: frame.midX, y: frame.maxY - 5), for: content) == nil)
            model.state = .collapsed
            #expect(model.dropTile(at: CGPoint(x: frame.midX + 60, y: y), for: content) == nil)
        }
    }

    @Test func levels() async throws {
        try await snapshot("3-volume", state: .peek, activity: ActivityContent(leading: .symbol("speaker.wave.2.fill"), trailing: .level(0.6), accessibilityLabel: ""))
        try await snapshot("4-meeting", state: .peek, activity: ActivityContent(leading: .symbol("video.fill", tint: .positive), trailing: .countdown(to: Date().addingTimeInterval(272), tint: .positive), accessibilityLabel: ""))
    }

    @Test func arrivals() async throws {
        try await snapshot("D-headphones", state: .peek, activity: HeadphonesModule.content(for: .init(name: "AirPods Pro", battery: 0.82)), attention: true)
        try await snapshot("E-download", state: .peek, activity: ActivityContent(leading: .symbol("arrow.down.circle.fill"), trailing: .progress(0.6), accessibilityLabel: ""))
        try await snapshot("F-mic-muted", state: .peek, activity: MicModule.content(for: .init(isLive: true, isMuted: true)))
    }

    @Test func dragging() async throws {
        try await snapshot("A-drop-actions", state: .expanded, overlay: .drop)
        try await snapshot("B-window-snap", state: .expanded, overlay: .snap)
    }

    @Test func lyrics() async throws { try await snapshot("C-lyrics", state: .expanded, showsLyrics: true) }

    @Test func untimedLyrics() async throws {
        let m = media(), saved = m.showsLyrics
        defer { m.showsLyrics = saved }
        m.showsLyrics = true
        m.setLyrics([], plain: (1...40).map { "Words nobody has timed, line \($0)" }.joined(separator: "\n"))
        try await snapshot("C-lyrics-untimed", state: .expanded, page: ModulePage(id: "a.b.home", title: "Home", symbol: "house.fill", view: AnyView(HomeView(media: m, calendar: nil))))
    }

    @Test func home() async throws { try await snapshot("5-home", state: .expanded) }

    @Test func spotify() async throws {
        let m = media(from: "com.spotify.client")
        m.isShuffling = true
        m.isLiked = true
        m.setLyrics([LyricLine(time: 0, text: "Headlights on the water")])
        try await snapshot("M-spotify", state: .expanded, page: ModulePage(id: "a.b.home", title: "Home", symbol: "house.fill", view: AnyView(HomeView(media: m, calendar: calendar()))))
        #expect(m.player == .spotify && media().player == nil)
    }

    @Test func tray() async throws {
        let store = ShelfStore(defaults: try #require(UserDefaults(suiteName: "snap-\(UUID().uuidString)")))
        let registry = ServiceRegistry()
        registry.register(ShelfStore.key) { store }
        let host = ModuleHost(services: registry)
        let shelf = ShelfModule()
        try host.register(ModuleRegistration(descriptor: ShelfModule.descriptor) { shelf })
        try await host.setEnabled(true, for: ShelfModule.descriptor.id)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tray-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["photo.jpg", "Contract.pdf", "Launch film.mp4"].map { folder.appendingPathComponent($0) }
        for file in files {
            try Data([0]).write(to: file)
            #expect(await FileActions.icon(for: file) != nil)
        }
        store.add(files)
        try await snapshot("6-tray", state: .expanded, page: ModulePage(id: ShelfModule.descriptor.id, title: "Tray", symbol: "tray.full", view: AnyView(ShelfView(module: shelf))))
    }

    @Test func looks() async throws {
        try await snapshot("L1-plum-round", state: .expanded) { $0.background = .plum; $0.corners = .round }
        try await snapshot("L2-midnight-crisp", state: .expanded) { $0.background = .midnight; $0.corners = .crisp }
    }

    @Test func extras() async throws {
        let news = ActivityContent(leading: .symbol("quote.opening"), trailing: .symbol("quote.closing"), accessibilityLabel: "Good morning", headline: "Good morning. One thing at a time.", typing: Typing(start: Date().addingTimeInterval(-1), speed: 12))
        try await snapshot("M1-typewriter", state: .peek, activity: news, attention: true)
        try await snapshot("M2-party", state: .collapsed) { _ in } extra: { $0.celebrate() }
        let prompter = PrompterModule(file: FileManager.default.temporaryDirectory.appending(path: "script-\(UUID().uuidString).txt"))
        prompter.script.text = String(repeating: "Hello and welcome. Today I want to show you something small that saves me an hour a day. ", count: 20)
        let page = ModulePage(id: TimerModule.descriptor.id, title: "Prompter", symbol: "text.alignleft", view: AnyView(PrompterView(module: prompter)))
        try await snapshot("M3-prompter-editor", state: .expanded, page: page)
        // Every picture is drawn in windows that close again, which would end the reading.
        prompter.pageShown()
        prompter.start()
        try await snapshot("M4-prompter", state: .expanded, page: page)
        #expect(prompter.isReading)
        prompter.leave()
    }

    @Test func clipboard() async throws {
        UserDefaults.standard.set(true, forKey: ClipboardService.agreed.key)
        defer { UserDefaults.standard.removeObject(forKey: ClipboardService.agreed.key) }
        let service = ClipboardService()
        let registry = ServiceRegistry()
        registry.register(ClipboardService.key) { service }
        let host = ModuleHost(services: registry)
        let clipboard = ClipboardModule()
        try host.register(ModuleRegistration(descriptor: ClipboardModule.descriptor) { clipboard })
        try await host.setEnabled(true, for: ClipboardModule.descriptor.id)
        service.insert(.init(kind: .text, text: "Remember to send the invoice before Friday and copy in the finance team."))
        service.insert(.init(kind: .color, text: "#FF6A88"))
        service.insert(.init(kind: .link, text: "https://github.com/vannaenae/Ulti-notch"))
        service.insert(.init(kind: .image, imageData: sampleArtwork(), imageType: "public.tiff"))
        try await snapshot("7-clipboard", state: .expanded, page: ModulePage(id: ClipboardModule.descriptor.id, title: "Clipboard", symbol: "doc.on.clipboard", view: AnyView(ClipboardView(module: clipboard))))
        UserDefaults.standard.set(false, forKey: ClipboardService.agreed.key)
        try await snapshot("7-clipboard-first", state: .expanded, page: ModulePage(id: ClipboardModule.descriptor.id, title: "Clipboard", symbol: "doc.on.clipboard", view: AnyView(ClipboardView(module: clipboard))))
        await host.instance(of: ClipboardModule.descriptor.id)?.deactivate()
    }

    @Test func granola() async throws {
        let page = { (m: GranolaModule) in ModulePage(id: TimerModule.descriptor.id, title: "Granola Notes", symbol: "note.text", view: AnyView(GranolaView(module: m))) }
        try await snapshot("G-granola-sign-in", state: .expanded, page: page(GranolaModule()))
        let notes = GranolaModule()
        let day = Calendar.current.startOfDay(for: Date())
        notes.phase = .ready
        notes.meetings = [("a", "Launch planning", 10.0), ("b", "Design review", -8), ("c", "Weekly catch-up", -14)].map { MeetingNote(id: $0.0, title: $0.1, date: day.addingTimeInterval($0.2 * 3600)) }
        notes.selected = "a"
        notes.notes["a"] = [NoteLine(.heading, "Decisions"), NoteLine(.bullet(level: 0), "Launch moves to the second week of March"), NoteLine(.bullet(level: 1), "Gives support a week to prepare"),
                            NoteLine(.heading, "Next steps"), NoteLine(.bullet(level: 0), "Send the pricing page to Sam"), NoteLine(.bullet(level: 0), "Book the photographer")]
        try await snapshot("G-granola", state: .expanded, page: page(notes))
    }

    @Test func agents() async throws {
        let page = { (m: AgentsModule) in ModulePage(id: TimerModule.descriptor.id, title: "AI Coding", symbol: "terminal.fill", view: AnyView(AgentsView(module: m))) }
        let new = AgentsModule()
        new.tools = [.claude: false, .codex: false]
        try await snapshot("H-agents-connect", state: .expanded, page: page(new))
        let busy = AgentsModule()
        _ = busy.board.handle(AgentEvent(tool: .codex, session: "1", name: "Stop", project: "landing-page"))
        _ = busy.board.handle(AgentEvent(tool: .claude, session: "2", name: "PostToolUse", project: "api", toolName: "Bash", detail: "npm run lint"))
        busy.usage = ClaudeUsage(session: .init(percent: 42, resetsAt: Date().addingTimeInterval(7800)), week: .init(percent: 81, resetsAt: Date().addingTimeInterval(3 * 86_400)), updatedAt: Date())
        try await snapshot("I-agents", state: .expanded, page: page(busy))
        let quiet = AgentsModule()
        quiet.tools = [.claude: true]
        quiet.usage = busy.usage
        quiet.tokens = AgentTokens(input: 11_478_000, output: 56_600, cached: 10_391_000)
        try await snapshot("I2-agents-usage", state: .expanded, page: page(quiet))
        quiet.needsUpdate = [.claude]
        try await snapshot("I11-agents-update", state: .expanded, page: page(quiet))
        quiet.needsUpdate = []
        let signedOut = AgentsModule()
        signedOut.tools = [.claude: true]
        signedOut.plan = .noLimits
        signedOut.tokens = quiet.tokens
        try await snapshot("I3-agents-sign-in", state: .expanded, page: page(signedOut))
        busy.tokens = quiet.tokens
        try await snapshot("I4-agents-all", state: .expanded, page: page(busy))
        busy.codexUsage = ClaudeUsage(session: .init(percent: 12, resetsAt: Date().addingTimeInterval(9000), name: "5 hours"), week: .init(percent: 93, resetsAt: Date().addingTimeInterval(2 * 86_400), name: "Week"), updatedAt: Date())
        try await snapshot("I7-agents-both-plans", state: .expanded, page: page(busy))
        quiet.tools = [.claude: true, .codex: true]
        quiet.codexUsage = busy.codexUsage
        try await snapshot("I8-agents-both-plans-quiet", state: .expanded, page: page(quiet))
        busy.codexUsage = nil
        busy.names = ["1": "New landing page", "2": "Fix the sign-in page so it remembers people"]
        try await snapshot("I5-agents-names", state: .expanded, page: page(busy))
        func used(_ id: String, _ tool: AgentTool, _ name: String?, _ project: String, _ tokens: AgentTokens, _ cost: Double?) -> AgentConversation {
            AgentConversation(id: id, tool: tool, name: name, project: project, tokens: tokens, cost: cost, updatedAt: Date())
        }
        let list = [used("2", .claude, "Fix the sign-in page so it remembers people", "api", AgentTokens(input: 11_478_000, output: 56_600), 12.4),
                    used("1", .codex, "New landing page", "landing-page", AgentTokens(input: 820_000, output: 9_100), 0.93),
                    used("4", .codex, nil, "experiments", AgentTokens(input: 4_000, output: 310), nil),
                    used("5", .claude, "Weekly numbers", "reports", AgentTokens(input: 96_000, output: 2_000), 0.31)]
        try await snapshot("I6-agents-conversations", state: .expanded, page: ModulePage(id: TimerModule.descriptor.id, title: "AI Coding", symbol: "terminal.fill",
                                                                                        view: AnyView(ConversationList(conversations: list) {})))
        let ask = AgentEvent(tool: .claude, session: "3", name: "PermissionRequest", project: "my-app", toolName: "Bash", detail: "git push origin main")
        _ = busy.board.handle(ask, request: UUID())
        try await snapshot("J-agents-ask", state: .expanded, page: page(busy))
        let current = try #require(busy.currentRequest)
        try await snapshot("K-agents-alert", state: .peek, activity: AgentsModule.asking(busy.title(current.session), current.request), attention: true)
        let working = AgentsModule()
        _ = working.board.handle(AgentEvent(tool: .claude, session: "5", name: "UserPromptSubmit", project: "api"), now: Date().addingTimeInterval(-754))
        for (name, file) in [("Read", "/x/Router.swift"), ("Edit", "/x/Router.swift"), ("Bash", "npm test")] {
            _ = working.board.handle(AgentEvent(tool: .claude, session: "5", name: "PreToolUse", project: "api", toolName: name, detail: file))
            if name != "Bash" { _ = working.board.handle(AgentEvent(tool: .claude, session: "5", name: "PostToolUse", project: "api", toolName: name, detail: file)) }
        }
        let running = try #require(working.board.foremost)
        try await snapshot("I9-agents-steps", state: .expanded, page: page(working))
        try await snapshot("K7-agents-working", state: .peek, activity: AgentsModule.progress(running, others: 1))
        try await snapshot("K8-agents-waiting", state: .peek, activity: AgentsModule.progress(current.session, others: 0))
        quiet.usage?.updatedAt = Date().addingTimeInterval(-3 * 3600)
        quiet.usage?.session?.percent = 100
        quiet.failedAt = Date()
        try await snapshot("I10-agents-old-numbers", state: .expanded, page: page(quiet))
        let limit = LimitWarning(tool: .claude, window: "5 hours", percent: 80, resetsAt: Date().addingTimeInterval(7800))
        try await snapshot("K4-agents-limit", state: .peek, activity: AgentsModule.limit(limit), attention: true)
        // As long as the line gets: on another day, with four digits in the time.
        let longest = try #require(Calendar.current.nextDate(after: Date().addingTimeInterval(86_400), matching: DateComponents(hour: 22, minute: 58, weekday: 4), matchingPolicy: .nextTime))
        let nearly = LimitWarning(tool: .claude, window: "Week", percent: 88, resetsAt: longest)
        try await snapshot("K6-agents-limit-week", state: .peek, activity: AgentsModule.limit(nearly), attention: true)
        let weekly = LimitWarning(tool: .codex, window: "Week", percent: 100, resetsAt: longest)
        try await snapshot("K5-agents-limit-reached", state: .peek, activity: AgentsModule.limit(weekly), attention: true)
        let sections = #"{"question":"Which sections should the page have?","header":"Sections","options":[{"label":"Prices","description":"What each plan costs, side by side"},{"label":"Reviews","description":"What people say about it"},{"label":"Questions","description":"Short answers to what people ask most often"},{"label":"Contact","description":"A form and an address"}],"multiSelect":true}"#
        let style = #"{"question":"Which style should the new page follow?","header":"Style","options":[{"label":"Match the rest of the site (Recommended)","description":"Same colours and type as now"},{"label":"Start fresh","description":"A new look, tried on this page first"}],"multiSelect":false}"#
        for (name, list) in [("K2-agents-question", style), ("K3-agents-questions", "\(sections),\(style)")] {
            let json = #"{"session_id":"4","hook_event_name":"PermissionRequest","cwd":"/x/landing-page","tool_name":"AskUserQuestion","tool_input":{"questions":[\#(list)]}}"#
            let asked = AgentsModule()
            let event = try #require(AgentEvent(tool: .claude, app: "com.apple.Terminal", json: Data(json.utf8)))
            _ = asked.board.handle(event, request: UUID())
            #expect(asked.currentRequest?.request.questions != nil)
            try await snapshot(name, state: .expanded, page: page(asked))
        }
    }

    @Test func downloads() async throws {
        let page = { (m: DownloadsModule) in ModulePage(id: TimerModule.descriptor.id, title: "Downloads", symbol: "arrow.down.circle.fill", view: AnyView(DownloadsView(module: m))) }
        let module = DownloadsModule(defaults: try #require(UserDefaults(suiteName: "snap-\(UUID().uuidString)")))
        try await snapshot("O-downloads-empty", state: .expanded, page: page(module))
        for name in ["Contract.pdf", "holiday-photos.zip", "A very long name for a film that somebody sent over yesterday evening.mp4"] {
            #expect(await FileActions.icon(named: name) != nil)
            module.show(.finished(name: name, file: URL(fileURLWithPath: "/d/\(name)")))
        }
        try await snapshot("O-downloads", state: .expanded, page: page(module))
        module.show(.running(count: 2, fraction: 0.4))
        try await snapshot("O-downloads-running", state: .expanded, page: page(module))
    }

    @Test func notesAndReminders() async throws {
        let page = { (note: NoteModule?, reminders: RemindersModule?) in
            ModulePage(id: TimerModule.descriptor.id, title: "Notes & Reminders", symbol: "square.and.pencil", view: AnyView(NotesView(note: note, reminders: reminders)))
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("note-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let note = NoteModule(file: folder.appendingPathComponent("note.txt")), reminders = RemindersModule()
        try await snapshot("P-notes-no-access", state: .expanded, page: page(note, reminders))
        reminders.hasAccess = true
        try await snapshot("P-notes-empty", state: .expanded, page: page(note, reminders))
        note.text = "Ideas for the talk\n- open with the demo\n- one slide on prices\n- leave ten minutes for questions"
        let day = Calendar.current.startOfDay(for: Date())
        reminders.items = [
            ReminderItem(id: "1", title: "Pay the electricity bill", due: day.addingTimeInterval(-36 * 3600)),
            ReminderItem(id: "2", title: "Send the slides", due: day.addingTimeInterval(23.9 * 3600), hasTime: true),
            ReminderItem(id: "3", title: "Call the dentist about moving the appointment", due: day),
            ReminderItem(id: "4", title: "Buy milk"),
        ]
        reminders.toggle(reminders.items[2])
        try await snapshot("P-notes", state: .expanded, page: page(note, reminders))
        try await snapshot("P-notes-only", state: .expanded, page: page(note, nil))
        try await snapshot("P-reminders-only", state: .expanded, page: page(nil, reminders))
    }

    @Test func tabsFollowTheUsersOrder() throws {
        let defaults = try #require(UserDefaults(suiteName: "tabs-\(UUID().uuidString)"))
        let preferences = IslandPreferences(defaults: defaults)
        let pages = ["a.b.one", "a.b.two", "a.b.three"].map { ModulePage(id: ModuleID(rawValue: $0), title: $0, symbol: "star", view: AnyView(EmptyView())) }
        let content = IslandContent()
        content.pages = preferences.arranged(pages)
        #expect(content.tabs.map(\.title) == ["a.b.one", "a.b.two", "a.b.three"])
        preferences.tabOrder = ["a.b.three", "a.b.gone", "a.b.one"]
        preferences.hiddenTabs = ["a.b.three"]
        content.pages = IslandPreferences(defaults: defaults).arranged(pages)
        #expect(content.pages.map(\.title) == ["a.b.three", "a.b.one", "a.b.two"] && content.tabs.map(\.title) == ["a.b.one", "a.b.two"])
        // Hidden ones still open when asked for by name.
        #expect(content.page("a.b.three")?.title == "a.b.three" && content.page(nil)?.title == "a.b.one")
    }

    @Test func accentIsRemembered() throws {
        defer { IslandAccent.shared.choice = .system }
        let defaults = try #require(UserDefaults(suiteName: "accent-\(UUID().uuidString)"))
        IslandPreferences(defaults: defaults).accent = .pink
        #expect(IslandAccent.shared.choice == .pink)
        IslandAccent.shared.choice = .system
        #expect(IslandPreferences(defaults: defaults).accent == .pink && IslandAccent.shared.choice == .pink)
    }

    @Test func palette() async throws { try await snapshot("L-palette", state: .expanded, overlay: .palette) }

    @Test func controls() async throws {
        let page = { (m: ControlsModule) in ModulePage(id: TimerModule.descriptor.id, title: "Controls", symbol: "switch.2", view: AnyView(ControlsView(module: m))) }
        try await snapshot("N-controls", state: .expanded, page: page(ControlsModule()))
        let busy = ControlsModule()
        busy.keepAwake.start(minutes: nil, now: Date())
        busy.shortcuts = ["Connect VPN", "Start my working day with music"]
        busy.notice = "“Connect VPN” didn't finish. Try it in the Shortcuts app"
        try await snapshot("N-controls-busy", state: .expanded, page: page(busy))

        let choices = ModulePage(id: TimerModule.descriptor.id, title: "Controls", symbol: "switch.2", view: AnyView(ControlsView(module: ControlsModule(), isChoosing: true)))
        try await snapshot("N-controls-awake-choices", state: .expanded, page: choices)
        try await snapshot("N-controls-awake-choices-large", state: .expanded, page: choices, size: 1.5)
        let awake = ControlsModule()
        awake.keepAwake.start(minutes: 72, now: Date())
        try await snapshot("N-controls-awake", state: .expanded, page: page(awake))
        try await snapshot("N-controls-awake-small", state: .expanded, page: page(awake), size: 0.85)
    }

    @Test func timer() async throws {
        let page = { (m: TimerModule) in ModulePage(id: TimerModule.descriptor.id, title: "Timer", symbol: "timer", view: AnyView(TimerView(module: m))) }
        try await snapshot("8-timer", state: .expanded, page: page(TimerModule()))
        let running = TimerModule()
        running.start(minutes: 25)
        try await snapshot("9-timer-running", state: .expanded, page: page(running))
        running.cancel()
    }
}

/// Makes text and symbols draw at three times size, whatever the test machine's screen.
private final class SharpWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 3 }
}
