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

    /// What this finish is called on a printing with a special kind of foil.
    func name(with foilTreatment: FoilTreatment?) -> LocalizedStringResource {
        if self == .foil, let foilTreatment {
            return foilTreatment.name
        }
        return name
    }
}
