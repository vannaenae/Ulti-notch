import SwiftUI

/// The colour of switches, selections and buttons in the notch.
@MainActor
@Observable
public final class IslandAccent {
    public enum Choice: String, CaseIterable, Sendable {
        case system, blue, teal, green, orange, red, pink, purple, gray

        public var color: Color {
            switch self {
            case .system: .accentColor
            case .blue: .blue
            case .teal: .teal
            case .green: .green
            case .orange: .orange
            case .red: .red
            case .pink: .pink
            case .purple: .purple
            case .gray: .gray
            }
        }
    }

    public static let shared = IslandAccent()
    public var choice = Choice.system
}

public extension Color {
    /// Views that read it are redrawn when the user picks another.
    @MainActor static var islandAccent: Color { IslandAccent.shared.choice.color }
}
