import Foundation

/// Magic's five colors, in their traditional order.
nonisolated enum ManaColor: CaseIterable, Sendable {
    case white, blue, black, red, green

    var name: LocalizedStringResource {
        switch self {
        case .white: "White"
        case .blue: "Blue"
        case .black: "Black"
        case .red: "Red"
        case .green: "Green"
        }
    }

    /// The letter that Scryfall uses for the color.
    var code: String {
        switch self {
        case .white: "W"
        case .blue: "U"
        case .black: "B"
        case .red: "R"
        case .green: "G"
        }
    }
}
