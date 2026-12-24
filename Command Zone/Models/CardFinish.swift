import Foundation

/// How a card's surface is printed.
nonisolated enum CardFinish: String, CaseIterable, Codable, Sendable {
    // The raw values are Scryfall's names.
    case regular = "nonfoil"
    case foil
    case etched

    var name: LocalizedStringResource {
        switch self {
        case .regular: "Regular"
        case .foil: "Foil"
        case .etched: "Etched Foil"
        }
    }
}
