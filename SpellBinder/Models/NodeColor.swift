import SwiftUI

/// The color of a node's icon.
///
/// The raw values are stored, so they can't change.
nonisolated enum NodeColor: String, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, teal, blue, indigo, purple, pink, brown
    /// Black in light mode and white in dark mode.
    case label

    var name: LocalizedStringResource {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .mint: "Mint"
        case .teal: "Teal"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        case .pink: "Pink"
        case .brown: "Brown"
        case .label: "Black or White"
        }
    }

    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .label: Color(uiColor: .label)
        }
    }

    /// A color for symbols on top of `color`.
    var symbolColor: Color {
        self == .label ? Color(uiColor: .systemBackground) : .white
    }
}
