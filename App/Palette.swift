import AppKit
import Modules
import NotchModuleKit
import NotchShell
import Services

/// What the command palette offers, built fresh each time it opens.
extension AppModel {
    func togglePalette() {
        content.palette = paletteItems()
        displays?.togglePalette()
        guard !Edition.isAppStore else { return }
        Task {
            let servers = await LocalServers.list()
            // Not added to what's there: opening twice quickly would list them twice.
            content.palette = paletteItems() + servers.flatMap(items)
        }
    }

    private func paletteItems() -> [PaletteItem] {
        var items = content.pages.map { page in
            PaletteItem(id: "page.\(page.id)", title: page.title, detail: "Open", keywords: ["go", "show"], symbol: page.symbol) { [weak self] in
                self?.displays?.open(page: page.id)
            }
        }
        // Not switched on yet, so there's no page to open: offer to switch it on.
        for descriptor in descriptors where !isOn(descriptor.id) {
            items.append(PaletteItem(id: "on.\(descriptor.id)", title: "Turn on \(descriptor.name)", keywords: [descriptor.summary], symbol: descriptor.symbolName) { [weak self] in
                Task {
                    await self?.setEnabled(true, descriptor.id)
                    if self?.content.pages.contains(where: { $0.id == descriptor.id }) == true { self?.displays?.open(page: descriptor.id) }
                }
            })
        }
        let commands = descriptors.flatMap { descriptor in
            descriptor.commands.map { command -> PaletteItem in
                let minutes = descriptor.id == TimerModule.descriptor.id ? TimerModule.minutes(for: command.id) : nil
                let detail = isOn(descriptor.id) ? minutes.map { "\($0) min" } ?? "" : "Turns on \(descriptor.name)"
                return PaletteItem(id: "\(descriptor.id).\(command.id)", title: command.title, detail: detail,
                            keywords: command.keywords + [descriptor.name], symbol: command.symbolName) { [weak self] in
                    Task { await self?.run(command.id, of: descriptor.id) }
                }
            }
        }
        items.insert(contentsOf: commands, at: content.pages.count)
        items.append(PaletteItem(id: "settings", title: "Settings", keywords: ["preferences", "options"], symbol: "gearshape.fill") { [weak self] in self?.windows.showSettings() })
        items.append(PaletteItem(id: "quit", title: "Quit UltiNotch", symbol: "power") { NSApp.terminate(nil) })
        return items
    }

    private func items(for server: LocalServer) -> [PaletteItem] {
        let words = ["port", "server", "localhost", server.command, server.project]
        return [
            PaletteItem(id: "open.\(server.id)", title: "Open localhost:\(server.port)", detail: "\(server.project) · \(server.command)", keywords: words, symbol: "network") {
                if let url = URL(string: "http://localhost:\(server.port)") { NSWorkspace.shared.open(url) }
            },
            PaletteItem(id: "stop.\(server.id)", title: "Stop localhost:\(server.port)", detail: "\(server.project) · \(server.command)", keywords: words + ["kill", "quit"], symbol: "stop.circle") {
                Task { await LocalServers.stop(server) }
            },
        ]
    }

    func run(_ command: String, of id: ModuleID) async {
        if !isOn(id) { await setEnabled(true, id) }
        // Still no permission: show where to give it, rather than nothing.
        if waiting.contains(id) { return showSettings(for: id) }
        await (host.instance(of: id) as? any NotchModule)?.perform(command: command)
    }

    func perform(_ action: ShortcutAction) {
        switch action {
        case .palette: togglePalette()
        case .clipboard:
            (host.instance(of: ClipboardModule.descriptor.id) as? ClipboardModule)?.startsInSearch = true
            displays?.toggle(page: ClipboardModule.descriptor.id, types: true)
        case .note: Task { await run("open", of: NoteModule.descriptor.id) }
        case .mute: Task { await run("mute", of: MicModule.descriptor.id) }
        case .timer: Task { await run("restart", of: TimerModule.descriptor.id) }
        case .snapLeft: Task { await run("left", of: WindowSnapModule.descriptor.id) }
        case .snapRight: Task { await run("right", of: WindowSnapModule.descriptor.id) }
        case .snapFull: Task { await run("full", of: WindowSnapModule.descriptor.id) }
        }
    }

    /// A shortcut for a switched-off feature is left to other apps.
    func isAvailable(_ action: ShortcutAction) -> Bool {
        switch action {
        case .palette: true
        case .clipboard: enabled.contains(ClipboardModule.descriptor.id)
        case .note: enabled.contains(NoteModule.descriptor.id)
        case .mute: enabled.contains(MicModule.descriptor.id)
        case .timer: enabled.contains(TimerModule.descriptor.id)
        case .snapLeft, .snapRight, .snapFull: isOn(WindowSnapModule.descriptor.id)
        }
    }
}
