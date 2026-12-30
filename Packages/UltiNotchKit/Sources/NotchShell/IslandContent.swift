import NotchModuleKit
import Observation
import SwiftUI

/// What every island shows. Shared by all displays; expansion state is per display.
@MainActor
@Observable
public final class IslandContent {
    public var resolution = ActivityResolution.empty
    public var pages: [ModulePage] = []
    /// The pages with a tab. The others open with their shortcut or from the command palette.
    public var tabs: [ModulePage] { pages.filter { !$0.isHidden } }
    func page(_ id: ModuleID?) -> ModulePage? { pages.first { $0.id == id } ?? tabs.first ?? pages.first }
    /// Right side of the open island's header (battery).
    public var status: AnyView?
    /// Page to show while a file drag hovers the island.
    public var dropPageID: ModuleID?
    /// Receives files dropped on the island. Nil when no module accepts drops.
    @ObservationIgnored public var onFileDrop: (@MainActor ([URL]) -> Void)?
    /// Choices shown while a file is held over the island. Empty means the tray takes it.
    public var dropActions: [DropAction] = []
    /// Set while window snapping is on. The first answers "is a window being dragged?".
    @ObservationIgnored public var isDraggingWindow: (@MainActor () -> Bool)?
    @ObservationIgnored public var windowDragWillStart: (@MainActor () -> Void)?
    @ObservationIgnored public var snapWindow: (@MainActor (CGRect) -> Void)?
    /// A module's own compact view for an activity, if it has one.
    @ObservationIgnored public var compactView: (@MainActor (LiveActivity, CompactSide) -> AnyView?)?
    /// What the command palette offers.
    public var palette: [PaletteItem] = []
    /// A page that needs the user now, so the island opens on it.
    @ObservationIgnored public var urgentPage: (@MainActor () -> ModuleID?)?
    /// The user opened an island while this alarm was on, so it ends on all of them.
    @ObservationIgnored public var alarmAnswered: (@MainActor (LiveActivity.ID) -> Void)?
    @ObservationIgnored public var openSettings: (@MainActor () -> Void)?
    /// The page that stays open wherever the pointer goes: a prompter that's running. Escape still closes it.
    @ObservationIgnored public var heldPage: (@MainActor () -> ModuleID?)?
    /// A prompter has the notch: news waits, and only what needs the user now is shown, small, beside the camera.
    public var isFocused = false
    /// When confetti was thrown. It's gone by itself.
    private(set) var celebration: Date?
    @ObservationIgnored private var celebrating: Task<Void, Never>?

    public func celebrate() {
        celebration = Date()
        celebrating?.cancel()
        celebrating = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Confetti.duration + 0.1))
            if !Task.isCancelled { self?.celebration = nil }
        }
    }

    public init() {}
}

public struct DropAction: Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    public let run: @MainActor ([URL]) -> Void

    public init(id: String, title: String, symbol: String, run: @escaping @MainActor ([URL]) -> Void) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.run = run
    }
}

public struct ModulePage: Identifiable {
    public let id: ModuleID
    public let title: String
    public let symbol: String
    public let view: AnyView
    /// The page has its own sideways scrolling, so swipes inside it don't change page.
    public let scrollsSideways: Bool
    public internal(set) var isHidden = false

    public init(id: ModuleID, title: String, symbol: String, view: AnyView, scrollsSideways: Bool = false) {
        self.scrollsSideways = scrollsSideways
        self.id = id
        self.title = title
        self.symbol = symbol
        self.view = view
    }
}
