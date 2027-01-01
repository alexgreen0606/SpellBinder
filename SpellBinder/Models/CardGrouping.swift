import Foundation

/// What the cards in one place are split into sections by. Each place has its own.
///
/// The raw values are stored, so they can't change.
nonisolated enum CardGrouping: String, CaseIterable, Sendable {
    case ungrouped, set, color, manaValue, rarity, finish

    var name: LocalizedStringResource {
        switch self {
        case .ungrouped: "None"
        case .set: "Set"
        case .color: "Color"
        case .manaValue: "Mana Value"
        case .rarity: "Rarity"
        case .finish: "Finish"
        }
    }
}

/// Cards that are shown together in a section.
struct CardGroup: Identifiable {
    /// Unique among all groupings, so that each can remember which of its groups are collapsed.
    let id: String
    /// `nil` if the cards aren't grouped.
    let name: String?
    var stacks: [CollectionCardStack]

    /// How many copies there are of all the cards together.
    var quantity: Int { stacks.reduce(0) { $0 + $1.quantity } }
}

/// The same for cards from Scryfall.
struct CardResultGroup: Identifiable {
    let id: String
    let name: String?
    let cards: [ScryfallClient.CardResult]
}

extension CardGrouping {
    /// What a card has in common with the others in its group.
    private struct Key {
        /// Stored with the groups that are collapsed, so it can't change.
        let id: String
        let name: String
        /// Where the group goes. Ones with the same rank go by name.
        var rank = 0.0

        /// For cards that are missing what they're grouped by. Always goes last.
        static var unknown: Key {
            Key(id: "unknown", name: String(localized: "Unknown"), rank: .infinity)
        }
    }

    /// Splits cards that are already sorted into groups, and keeps their order in each. Only has groups with
    /// cards in them.
    func groups(of stacks: [CollectionCardStack], sorting: CardSorting) -> [CardGroup] {
        split(stacks, sorting: sorting, traits: \.card.groupingTraits).map { id, name, stacks in
            CardGroup(id: id, name: name, stacks: stacks)
        }
    }

    /// The same for cards from Scryfall.
    func groups(of cards: [ScryfallClient.CardResult], sorting: CardSorting) -> [CardResultGroup] {
        split(cards, sorting: sorting, traits: \.groupingTraits).map { id, name, cards in
            CardResultGroup(id: id, name: name, cards: cards)
        }
    }

    private func split<Item>(
        _ items: [Item],
        sorting: CardSorting,
        traits: (Item) -> CardGroupingTraits
    ) -> [(id: String, name: String?, items: [Item])] {
        guard self != .ungrouped else {
            return items.isEmpty ? [] : [(rawValue, nil, items)]
        }
        var groups: [(key: Key, items: [Item])] = []
        var indices: [String: Int] = [:]
        for item in items {
            let key = key(of: traits(item))
            if let index = indices[key.id] {
                groups[index].items.append(item)
            } else {
                indices[key.id] = groups.count
                groups.append((key, [item]))
            }
        }
        if isOrdered(by: sorting.criterion) {
            groups = groups.filter { $0.key.rank < .infinity } + groups.filter { $0.key.rank == .infinity }
        } else {
            groups.sort { first, second in
                if first.key.rank != second.key.rank {
                    return first.key.rank < second.key.rank
                }
                return first.key.name.localizedStandardCompare(second.key.name) == .orderedAscending
            }
        }
        return groups.map { key, items in
            ("\(rawValue).\(key.id)", key.name, items)
        }
    }

    /// Whether sorting the cards also puts their groups in order, like the newest set first.
    private func isOrdered(by criterion: CardSorting.Criterion) -> Bool {
        switch self {
        case .set: criterion == .set || criterion == .releaseDate
        case .color: criterion == .color || criterion == .review
        case .manaValue: criterion == .manaValue
        case .rarity: criterion == .rarity
        case .ungrouped, .finish: false
        }
    }

    private func key(of card: CardGroupingTraits) -> Key {
        switch self {
        case .ungrouped: .unknown
        case .set: Key(id: card.setCode, name: card.setName)
        case .color: colorKey(of: card)
        case .manaValue: manaValueKey(of: card)
        case .rarity: rarityKey(of: card)
        case .finish: finishKey(of: card)
        }
    }

    /// One group for each color, then one for cards with several, then one for cards without any.
    private func colorKey(of card: CardGroupingTraits) -> Key {
        guard let codes = card.colorCodes else { return .unknown }
        let colorCount = ManaColor.allCases.count
        if codes.isEmpty {
            return Key(id: "colorless", name: String(localized: "Colorless"), rank: Double(colorCount + 1))
        }
        if codes.count > 1 {
            return Key(id: "multicolor", name: String(localized: "Multicolor"), rank: Double(colorCount))
        }
        guard let index = ManaColor.allCases.firstIndex(where: { $0.code == codes }) else { return .unknown }
        return Key(id: codes, name: String(localized: ManaColor.allCases[index].name), rank: Double(index))
    }

    private func manaValueKey(of card: CardGroupingTraits) -> Key {
        guard let manaValue = card.manaValue else { return .unknown }
        // Some joke cards have half a mana in their cost.
        return Key(
            id: "\(manaValue)",
            name: String(localized: "Mana Value \(manaValue.formatted())"),
            rank: manaValue
        )
    }

    private func rarityKey(of card: CardGroupingTraits) -> Key {
        guard let rarity = card.rarityName.flatMap(CardRarity.init(rawValue:)),
              let index = CardRarity.allCases.firstIndex(of: rarity)
        else { return .unknown }
        return Key(id: rarity.rawValue, name: String(localized: rarity.name), rank: Double(index))
    }

    private func finishKey(of card: CardGroupingTraits) -> Key {
        let finish = card.finish
        let index = CardFinish.allCases.firstIndex(of: finish) ?? 0
        return Key(id: finish.rawValue, name: String(localized: finish.name), rank: Double(index))
    }
}

/// Everything about a card that decides which group it's in.
private struct CardGroupingTraits {
    let setCode: String
    let setName: String
    let colorCodes: String?
    let manaValue: Double?
    let rarityName: String?
    let finish: CardFinish
}

private extension CollectionCard {
    var groupingTraits: CardGroupingTraits {
        CardGroupingTraits(
            setCode: setCode,
            setName: setName,
            colorCodes: colorCodes,
            manaValue: manaValue,
            rarityName: rarityName,
            finish: finish
        )
    }
}

private extension ScryfallClient.CardResult {
    var groupingTraits: CardGroupingTraits {
        CardGroupingTraits(
            setCode: setCode,
            setName: setName,
            colorCodes: colorCodes,
            manaValue: manaValue,
            rarityName: rarityName,
            finish: defaultFinish
        )
    }
}

/// The groups whose cards are hidden, by their IDs.
nonisolated struct CollapsedCardGroups: Equatable, Sendable {
    private var ids: Set<String> = []

    func contains(_ group: CardGroup) -> Bool { contains(group.id) }
    func contains(_ id: CardGroup.ID) -> Bool { ids.contains(id) }

    mutating func toggle(_ group: CardGroup) { toggle(group.id) }
    mutating func toggle(_ id: CardGroup.ID) { ids.formSymmetricDifference([id]) }
}

/// Only stored on this device, because syncing them would be wasteful.
extension CollapsedCardGroups {
    init(savedFor place: CardPlace) {
        ids = Set(UserDefaults.standard.stringArray(forKey: Self.key(for: place)) ?? [])
    }

    func save(for place: CardPlace) {
        UserDefaults.standard.set(ids.isEmpty ? nil : ids.sorted(), forKey: Self.key(for: place))
    }

    private static func key(for place: CardPlace) -> String {
        "collapsedCardGroups.\(place.node?.uuid.uuidString ?? place.library.rawValue)"
    }
}
