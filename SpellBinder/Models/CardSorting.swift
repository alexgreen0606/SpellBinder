import Foundation

/// The order that the cards in one place are shown in. Each place has its own.
nonisolated struct CardSorting: Hashable, Sendable {
    /// The raw values are stored, so they can't change.
    enum Direction: String, CaseIterable, Sendable {
        case ascending, descending

        var name: LocalizedStringResource {
            switch self {
            case .ascending: "Ascending"
            case .descending: "Descending"
            }
        }

        fileprivate var sortOrder: SortOrder {
            switch self {
            case .ascending: .forward
            case .descending: .reverse
            }
        }
    }

    /// What to sort by. The same as what Scryfall can sort a search by, so that it's the same everywhere in the app.
    ///
    /// The raw values are stored, so they can't change.
    enum Criterion: String, CaseIterable, Sendable {
        case name, releaseDate, set, rarity, color
        case usd = "value"
        case eur, tix, manaValue, power, toughness, artist, edhrecRank, pennyRank, review

        var name: LocalizedStringResource {
            switch self {
            case .name: "Name"
            case .releaseDate: "Release Date"
            case .set: "Set & Number"
            case .rarity: "Rarity"
            case .color: "Color"
            case .usd: "Price in USD"
            case .eur: "Price in EUR"
            case .tix: "Price in TIX"
            case .manaValue: "Mana Value"
            case .power: "Power"
            case .toughness: "Toughness"
            case .artist: "Artist"
            case .edhrecRank: "EDHREC Rank"
            case .pennyRank: "Penny Dreadful Rank"
            case .review: "Set Review"
            }
        }

        /// The direction that has the most interesting cards first, like the newest or the most expensive ones.
        var usualDirection: Direction {
            switch self {
            case .releaseDate, .rarity, .usd, .eur, .tix, .power, .toughness: .descending
            case .name, .set, .color, .manaValue, .artist, .edhrecRank, .pennyRank, .review: .ascending
            }
        }
    }

    /// What searches start with.
    static let mostPopular = CardSorting(criterion: .edhrecRank)

    var criterion = Criterion.name
    var direction = Direction.ascending
}

/// Lets the user's choice be stored.
nonisolated extension CardSorting: RawRepresentable {
    init?(rawValue: String) {
        let parts = rawValue.split(separator: " ").map(String.init)
        // Older versions of the app could sort by just the number.
        let criterionName = parts.first == "number" ? Criterion.set.rawValue : parts.first
        guard parts.count == 2,
              let criterion = criterionName.flatMap(Criterion.init(rawValue:)),
              let direction = Direction(rawValue: parts[1])
        else { return nil }
        self.init(criterion: criterion, direction: direction)
    }

    var rawValue: String { "\(criterion.rawValue) \(direction.rawValue)" }
}

extension CardSorting {
    /// By name, then printing. Decides the order of cards that are otherwise equal.
    private static let defaultDescriptors = [
        SortDescriptor(\CollectionCard.printedName),
        SortDescriptor(\CollectionCard.setName),
        SortDescriptor(\CollectionCard.collectorNumber),
        SortDescriptor(\CollectionCard.finishName),
        SortDescriptor(\CollectionCard.languageCode),
        // Only matters for copies in different places, among search results.
        SortDescriptor(\CollectionCard.dateAdded),
    ]

    /// Does as much of the sorting as the database can. `stacks(of:prices:)` does the rest.
    var descriptors: [SortDescriptor<CollectionCard>] {
        let order = direction.sortOrder
        let descriptors: [SortDescriptor<CollectionCard>] = switch criterion {
        case .name: [SortDescriptor(\.printedName, order: order)]
        case .set: [SortDescriptor(\.setName, order: order), SortDescriptor(\.collectorNumber, order: order)]
        case .releaseDate: [SortDescriptor(\.releaseDate, order: order)]
        case .manaValue: [SortDescriptor(\.manaValue, order: order)]
        case .rarity, .color, .usd, .eur, .tix, .power, .toughness, .artist, .edhrecRank, .pennyRank, .review: []
        }
        return descriptors + Self.defaultDescriptors
    }

    /// Finishes sorting cards that were loaded with `descriptors`, and puts copies of the same card together.
    @MainActor
    func stacks(of cards: [CollectionCard], prices: CardPrices) -> [CollectionCardStack] {
        let stacks = CollectionCardStack.stacks(of: cards)
        return switch criterion {
        case .rarity: sort(stacks) { $0.card.rarityRank }
        case .color: sort(stacks) { $0.card.colorRank }
        case .usd: sort(stacks) { prices.price(of: $0.card) }
        case .eur: sort(stacks) { prices.euroPrice(of: $0.card) }
        case .tix: sort(stacks) { prices.ticketPrice(of: $0.card) }
        case .power: sort(stacks) { $0.card.power }
        case .toughness: sort(stacks) { $0.card.toughness }
        case .artist: sort(stacks) { $0.card.artistSortName }
        case .edhrecRank: sort(stacks) { prices.edhrecRank(of: $0.card) }
        case .pennyRank: sort(stacks) { prices.pennyRank(of: $0.card) }
        case .review: sort(stacks) { $0.card.reviewRank }
        case .name, .set, .releaseDate, .manaValue: stacks
        }
    }

    /// Stacks without a key go last in both directions. Equal ones stay in the same order.
    @MainActor
    private func sort<Key: Comparable>(
        _ stacks: [CollectionCardStack],
        by key: (CollectionCardStack) -> Key?
    ) -> [CollectionCardStack] {
        let items = stacks.enumerated().map { (offset: $0.offset, stack: $0.element, key: key($0.element)) }
        return items.sorted { first, second in
            switch (first.key, second.key) {
            case (let firstKey?, let secondKey?) where firstKey != secondKey:
                direction == .ascending ? firstKey < secondKey : firstKey > secondKey
            case (_?, nil): true
            case (nil, _?): false
            default: first.offset < second.offset
            }
        }
        .map(\.stack)
    }
}

private extension CollectionCard {
    var rarityRank: Int? {
        rarityName.flatMap(CardRarity.init(rawValue:)).flatMap(CardRarity.allCases.firstIndex)
    }

    /// Higher than the rank of any colors.
    private static let colorlessRank = 1000

    /// White, blue, black, red, green, then cards with several colors, then colorless ones.
    var colorRank: Int? {
        guard let colorCodes else { return nil }
        guard !colorCodes.isEmpty else { return Self.colorlessRank }
        // Counts the colors first. Cards with as many colors go by the first one that's different.
        return "WUBRG".reduce(colorCodes.count) { rank, code in
            rank * 2 + (colorCodes.contains(code) ? 0 : 1)
        }
    }

    /// By color, then mana value. The order that people talk about the cards of a new set in.
    var reviewRank: Double? {
        // Higher than any mana value.
        colorRank.map { Double($0) * 10_000_000 + (manaValue ?? 0) }
    }

    /// Doesn't depend on capital letters or accents.
    var artistSortName: String? {
        guard let artist, !artist.isEmpty else { return nil }
        return artist.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
