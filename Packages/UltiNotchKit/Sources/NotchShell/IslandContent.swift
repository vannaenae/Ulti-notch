import NotchModuleKit
import Observation
import SwiftUI

/// What every island shows. Shared by all displays; expansion state is per display.
@MainActor
@Observable
public final class IslandContent {
    public var resolution = ActivityResolution.empty
    public var pages: [ModulePage] = []
    /// Right side of the open island's header (battery).
    public var status: AnyView?
    /// Page to show while a file drag hovers the island.
    public var dropPageID: ModuleID?
    /// Receives files dropped on the island. Nil when no module accepts drops.
    @ObservationIgnored public var onFileDrop: (@MainActor ([URL]) -> Void)?
    /// A module's own compact view for an activity, if it has one.
    @ObservationIgnored public var compactView: (@MainActor (LiveActivity, CompactSide) -> AnyView?)?
    @ObservationIgnored public var openSettings: (@MainActor () -> Void)?

    public init() {}
}

public struct ModulePage: Identifiable {
    public let id: ModuleID
    public let title: String
    public let symbol: String
    public let view: AnyView
    /// The page has its own sideways scrolling, so swipes inside it don't change page.
    public let scrollsSideways: Bool

    public init(id: ModuleID, title: String, symbol: String, view: AnyView, scrollsSideways: Bool = false) {
        self.scrollsSideways = scrollsSideways
        self.id = id
        self.title = title
        self.symbol = symbol
        self.view = view
    }
}
