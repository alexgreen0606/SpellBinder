import Foundation

/// The order that the cards in one place are shown in. Each place has its own.
nonisolated struct CardSorting: Equatable, Sendable {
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

    /// What to sort by.
    ///
    /// The raw values are stored, so they can't change.
    enum Criterion: String, CaseIterable, Sendable {
        case dateAdded, name, number, set, releaseDate, color, manaValue, rarity, value, quantity

        var name: LocalizedStringResource {
            switch self {
            case .dateAdded: "Date Added"
            case .name: "Name"
            case .number: "Number"
            case .set: "Set"
            case .releaseDate: "Release Date"
            case .color: "Color"
            case .manaValue: "Mana Value"
            case .rarity: "Rarity"
            case .value: "Value"
            case .quantity: "Quantity"
            }
        }
    }

    var criterion = Criterion.dateAdded
    var direction = Direction.descending
}

/// Lets the user's choice be stored.
nonisolated extension CardSorting: RawRepresentable {
    init?(rawValue: String) {
        let parts = rawValue.split(separator: " ").map(String.init)
        guard parts.count == 2,
              let criterion = Criterion(rawValue: parts[0]),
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
    ]

    /// Does as much of the sorting as the database can. `stacks(of:prices:)` does the rest.
    var descriptors: [SortDescriptor<CollectionCard>] {
        let order = direction.sortOrder
        let descriptors: [SortDescriptor<CollectionCard>] = switch criterion {
        case .name: [SortDescriptor(\.printedName, order: order)]
        case .number: [SortDescriptor(\.collectorNumber, order: order)]
        // Like in a binder, a set always starts with its first card.
        case .set: [SortDescriptor(\.setName, order: order), SortDescriptor(\.collectorNumber)]
        case .releaseDate: [SortDescriptor(\.releaseDate, order: order)]
        case .manaValue: [SortDescriptor(\.manaValue, order: order)]
        case .dateAdded: [SortDescriptor(\.dateAdded, order: order)]
        case .color, .rarity, .value, .quantity: []
        }
        return descriptors + Self.defaultDescriptors
    }

    /// Finishes sorting cards that were loaded with `descriptors`. Puts copies of the same card together,
    /// unless they're sorted by when they were added.
    @MainActor
    func stacks(of cards: [CollectionCard], prices: CardPrices) -> [CollectionCardStack] {
        guard criterion != .dateAdded else {
            return cards.map { CollectionCardStack($0) }
        }
        let stacks = CollectionCardStack.stacks(of: cards)
        return switch criterion {
        case .color: sort(stacks) { $0.card.colorRank }
        case .rarity: sort(stacks) { $0.card.rarityRank }
        case .value: sort(stacks) { prices.price(of: $0.card) }
        case .quantity: sort(stacks) { $0.quantity }
        case .dateAdded, .name, .number, .set, .releaseDate, .manaValue: stacks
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

    /// White, blue, black, red, green, then cards with several colors, then colorless ones.
    var colorRank: Int? {
        guard let colorCodes else { return nil }
        guard !colorCodes.isEmpty else { return .max }
        // Counts the colors first. Cards with as many colors go by the first one that's different.
        return "WUBRG".reduce(colorCodes.count) { rank, code in
            rank * 2 + (colorCodes.contains(code) ? 0 : 1)
        }
    }
}
