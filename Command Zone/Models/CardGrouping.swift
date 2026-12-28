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
        guard self != .ungrouped else {
            return stacks.isEmpty ? [] : [CardGroup(id: rawValue, name: nil, stacks: stacks)]
        }
        var groups: [(key: Key, stacks: [CollectionCardStack])] = []
        var indices: [String: Int] = [:]
        for stack in stacks {
            let key = key(of: stack.card)
            if let index = indices[key.id] {
                groups[index].stacks.append(stack)
            } else {
                indices[key.id] = groups.count
                groups.append((key, [stack]))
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
        return groups.map { key, stacks in
            CardGroup(id: "\(rawValue).\(key.id)", name: key.name, stacks: stacks)
        }
    }

    /// Whether sorting the cards also puts their groups in order, like the newest set first.
    private func isOrdered(by criterion: CardSorting.Criterion) -> Bool {
        switch self {
        case .set: criterion == .set || criterion == .releaseDate
        case .color: criterion == .color
        case .manaValue: criterion == .manaValue
        case .rarity: criterion == .rarity
        case .ungrouped, .finish: false
        }
    }

    private func key(of card: CollectionCard) -> Key {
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
    private func colorKey(of card: CollectionCard) -> Key {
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

    private func manaValueKey(of card: CollectionCard) -> Key {
        guard let manaValue = card.manaValue else { return .unknown }
        // Some joke cards have half a mana in their cost.
        return Key(
            id: "\(manaValue)",
            name: String(localized: "Mana Value \(manaValue.formatted())"),
            rank: manaValue
        )
    }

    private func rarityKey(of card: CollectionCard) -> Key {
        guard let rarity = card.rarityName.flatMap(CardRarity.init(rawValue:)),
              let index = CardRarity.allCases.firstIndex(of: rarity)
        else { return .unknown }
        return Key(id: rarity.rawValue, name: String(localized: rarity.name), rank: Double(index))
    }

    private func finishKey(of card: CollectionCard) -> Key {
        let finish = card.finish
        let index = CardFinish.allCases.firstIndex(of: finish) ?? 0
        return Key(id: finish.rawValue, name: String(localized: finish.name), rank: Double(index))
    }
}

/// The groups whose cards are hidden, by their IDs.
nonisolated struct CollapsedCardGroups: Equatable, Sendable {
    private var ids: Set<String> = []

    func contains(_ group: CardGroup) -> Bool { ids.contains(group.id) }

    mutating func toggle(_ group: CardGroup) {
        ids.formSymmetricDifference([group.id])
    }
}

/// Only stored on this device, because syncing them would be wasteful.
extension CollapsedCardGroups {
    /// The ones in `node`, or at the top level if it's `nil`.
    init(savedFor node: CollectionNode?) {
        ids = Set(UserDefaults.standard.stringArray(forKey: Self.key(for: node)) ?? [])
    }

    func save(for node: CollectionNode?) {
        UserDefaults.standard.set(ids.isEmpty ? nil : ids.sorted(), forKey: Self.key(for: node))
    }

    private static func key(for node: CollectionNode?) -> String {
        guard let node else { return "collapsedCardGroups" }
        return "collapsedCardGroups.\(node.uuid.uuidString)"
    }
}
