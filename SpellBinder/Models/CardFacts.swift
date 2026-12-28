import Foundation

/// What Scryfall knows about a card that's the same for all of its printings.
nonisolated struct CardFacts: Decodable, Sendable {
    /// Everything that's printed on one side or part of a card, with its current official wording.
    struct Face: Decodable, Hashable, Sendable {
        let name: String
        let typeLine: String?
        /// Has a code in braces for each symbol, like `{2}{W/U}`. Empty for cards that can't be cast.
        let manaCost: String?
        /// Can have symbols in it too, and has a line for each ability.
        let oracleText: String?
        /// Only for creatures and vehicles. Can have other characters than digits, like `*`.
        let power: String?
        let toughness: String?
        /// Only for planeswalkers.
        let loyalty: String?
        /// Only for battles.
        let defense: String?
    }

    /// A token that the card makes, or another card that it's meant to be used with.
    struct RelatedCard: Decodable, Identifiable, Sendable {
        /// Scryfall's ID for one of its printings.
        let id: UUID
        let name: String
        let typeLine: String
    }

    /// Usually just one.
    let faces: [Face]
    /// The colors that a Commander deck needs to have to include the card, in their traditional order.
    let colorIdentity: [ManaColor]
    let legalities: [CardFormat: CardLegality]
    /// Whether it's on the list of cards that make a Commander deck count as more powerful.
    let isGameChanger: Bool
    /// Whether it's on the list of cards that will never be printed again.
    let isReserved: Bool
    /// How many cards are in more Commander decks, plus one. `nil` if it isn't ranked, like basic lands.
    let edhrecRank: Int?
    let relatedCards: [RelatedCard]

    private enum CodingKeys: String, CodingKey {
        case cardFaces, colorIdentity, legalities, gameChanger, reserved, edhrecRank, allParts
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let cardFaces = try container.decodeIfPresent([Face].self, forKey: .cardFaces) ?? []
        // Both sides of a reversible card are the same.
        var seenFaces = Set<Face>()
        let uniqueFaces = cardFaces.filter { seenFaces.insert($0).inserted }
        faces = uniqueFaces.isEmpty ? [try Face(from: decoder)] : uniqueFaces

        let colorCodes = try container.decodeIfPresent([String].self, forKey: .colorIdentity) ?? []
        colorIdentity = ManaColor.allCases.filter { colorCodes.contains($0.code) }

        let legalityNames = try container.decodeIfPresent([String: String].self, forKey: .legalities) ?? [:]
        legalities = Dictionary(
            uniqueKeysWithValues: legalityNames.compactMap { formatName, legalityName in
                guard let format = CardFormat(rawValue: formatName),
                      let legality = CardLegality(rawValue: legalityName)
                else { return nil }
                return (format, legality)
            }
        )
        isGameChanger = try container.decodeIfPresent(Bool.self, forKey: .gameChanger) ?? false
        isReserved = try container.decodeIfPresent(Bool.self, forKey: .reserved) ?? false
        edhrecRank = try container.decodeIfPresent(Int.self, forKey: .edhrecRank)

        // Scryfall includes the card itself. Tokens can share a name with each other, though.
        let ownNames = [faces[0].name, faces.map(\.name).joined(separator: " // ")]
        relatedCards = (try container.decodeIfPresent([RelatedCard].self, forKey: .allParts) ?? [])
            .filter { !ownNames.contains($0.name) }
    }
}

/// Web pages about a printing.
nonisolated struct CardLinks: Decodable, Sendable {
    let scryfall: URL?
    let edhrec: URL?
    /// Where to buy it.
    let tcgplayer: URL?

    private enum CodingKeys: String, CodingKey {
        case scryfallUri, relatedUris, purchaseUris
    }

    private struct RelatedPages: Decodable {
        let edhrec: URL?
    }

    private struct Shops: Decodable {
        let tcgplayer: URL?
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scryfall = try container.decodeIfPresent(URL.self, forKey: .scryfallUri)
        edhrec = try container.decodeIfPresent(RelatedPages.self, forKey: .relatedUris)?.edhrec
        tcgplayer = try container.decodeIfPresent(Shops.self, forKey: .purchaseUris)?.tcgplayer
    }
}

/// A set of rules about which cards can be in a deck, starting with the most popular.
nonisolated enum CardFormat: String, CaseIterable, Sendable {
    // The raw values are Scryfall's names.
    case commander, standard, pioneer, modern, legacy, vintage, pauper, brawl, standardbrawl
    case alchemy, historic, timeless, gladiator, oathbreaker, paupercommander, duel, premodern, oldschool
    case predh, penny

    var name: LocalizedStringResource {
        switch self {
        case .commander: "Commander"
        case .standard: "Standard"
        case .pioneer: "Pioneer"
        case .modern: "Modern"
        case .legacy: "Legacy"
        case .vintage: "Vintage"
        case .pauper: "Pauper"
        case .brawl: "Brawl"
        case .standardbrawl: "Standard Brawl"
        case .alchemy: "Alchemy"
        case .historic: "Historic"
        case .timeless: "Timeless"
        case .gladiator: "Gladiator"
        case .oathbreaker: "Oathbreaker"
        case .paupercommander: "Pauper Commander"
        case .duel: "Duel Commander"
        case .premodern: "Premodern"
        case .oldschool: "Old School"
        case .predh: "PreDH"
        case .penny: "Penny Dreadful"
        }
    }
}

nonisolated enum CardLegality: String, Sendable {
    // The raw values are Scryfall's names.
    case legal, restricted, banned
    case notLegal = "not_legal"

    var name: LocalizedStringResource {
        switch self {
        case .legal: "Legal"
        case .restricted: "Restricted"
        case .banned: "Banned"
        case .notLegal: "Not Legal"
        }
    }
}
