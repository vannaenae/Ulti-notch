import Foundation

/// What the welcome guide ends with: three things that work now, not a list of everything.
public struct FirstThing: Equatable, Sendable, Identifiable {
    public let id: String, symbol: String, title: String, detail: String

    /// What each needs to be worth mentioning, the most useful first.
    public enum Ready: String, CaseIterable, Sendable { case agents, calendar, music, tray, snap, timer, controls, note }

    public static func pick(_ ready: Set<Ready>, palette: String?) -> [FirstThing] {
        var things = Ready.allCases.filter(ready.contains).map(thing)
        // Always works, so it fills a gap but never pushes out something the user switched on.
        if let palette { things.insert(FirstThing(id: "palette", symbol: "keyboard", title: "Press \(palette)", detail: "Type what you want to do."), at: min(2, things.count)) }
        return Array(things.prefix(3))
    }

    private static func thing(_ ready: Ready) -> FirstThing {
        switch ready {
        case .agents: FirstThing(id: "agents", symbol: "terminal.fill", title: "Leave a coding session running", detail: "The notch says when it needs you, and when it's done.")
        case .calendar: FirstThing(id: "calendar", symbol: "calendar", title: "Point at the notch before a meeting", detail: "See what's next, and join from there.")
        case .music: FirstThing(id: "music", symbol: "play.fill", title: "Play a song", detail: "Point at the notch to pause, skip or seek.")
        case .tray: FirstThing(id: "tray", symbol: "tray.and.arrow.down.fill", title: "Drag a file to the notch", detail: "Keep it there, or turn it into another format.")
        case .snap: FirstThing(id: "snap", symbol: "rectangle.split.2x1", title: "Drag a window to the notch", detail: "Let go on a layout.")
        case .timer: FirstThing(id: "timer", symbol: "timer", title: "Start a timer", detail: "25 minutes is one click on the Timer page.")
        case .controls: FirstThing(id: "controls", symbol: "switch.2", title: "Keep your Mac awake", detail: "One click on the Controls page.")
        case .note: FirstThing(id: "note", symbol: "note.text", title: "Jot something down", detail: "On the Notes page. It's kept.")
        }
    }
}
