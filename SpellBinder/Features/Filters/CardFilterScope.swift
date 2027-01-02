import SwiftUI

/// Which cards are filtered. Decides which filters there are for them.
enum CardFilterScope {
    /// Every card there is.
    case everything
    /// The cards of one set, from Scryfall.
    case set
    /// The user's own cards, without Scryfall's help. Everything has to be known about them already.
    case owned

    func includes(_ item: CardFilterItem) -> Bool {
        switch self {
        case .everything: true
        case .set: !Self.sameInSet.contains(item)
        case .owned: !Self.onlyOnScryfall.contains(item)
        }
    }

    /// The options of a field. Some of them only Scryfall knows about.
    func options(of field: CardFilters.ChoiceField) -> [CardFilterOption] {
        guard self == .owned, let unknown = Self.optionsOnlyOnScryfall[field] else { return field.options }
        return field.options.filter { !unknown.contains($0.value) }
    }

    /// What every card in a set has in common. A set's page always has its tokens and other extras.
    private static let sameInSet: Set<CardFilterItem> = [
        .choice(.set), .choice(.setType), .choice(.block), .number(.year), .releaseDates, .extras,
    ]

    /// Needs to know about other printings, or what people on Scryfall have said about a card. The prices of the user's own cards
    /// are already the ones for their finish.
    private static let onlyOnScryfall: Set<CardFilterItem> = [
        .choice(.block), .choice(.cube), .choice(.landCycle), .choice(.new),
        .choice(.printedInSet), .choice(.printedInRarity), .choice(.printedInGame), .choice(.printedInLanguage),
        .number(.printCount), .number(.usdFoil),
        .text(.lore), .text(.functionTags), .text(.artTags), .text(.syntax),
        .extras,
    ]

    private static let optionsOnlyOnScryfall: [CardFilters.ChoiceField: Set<String>] = [
        .deckRole: ["brawler", "paupercommander", "duelcommander"],
        .finish: ["glossy"],
        .promo: ["ampersand"],
        .language: ["any"],
        .characteristic: ["spell", "modal", "etb", "frenchvanilla", "funny", "alchemy"],
        .printing: ["unique", "default", "atypical", "masterpiece"],
    ]
}

extension EnvironmentValues {
    @Entry var cardFilterScope = CardFilterScope.everything
}
