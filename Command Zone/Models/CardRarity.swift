import Foundation

/// How rare a printing is within its set, starting with the most common.
nonisolated enum CardRarity: String, CaseIterable, Sendable {
    // The raw values are Scryfall's names.
    case common, uncommon, rare, mythic, special, bonus

    var name: LocalizedStringResource {
        switch self {
        case .common: "Common"
        case .uncommon: "Uncommon"
        case .rare: "Rare"
        case .mythic: "Mythic Rare"
        case .special: "Special"
        case .bonus: "Bonus"
        }
    }
}
