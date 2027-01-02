import Foundation

/// What cards can be filtered by, besides what a `CollectionCard` stores.
///
/// Has the same names as Scryfall's own format, so that it can be read from there and from a saved copy. Everything is
/// optional, because each kind of card leaves something out.
nonisolated struct CardTraits: Codable, Hashable, Sendable {
    /// One side or part of a card.
    struct Face: Codable, Hashable, Sendable {
        var name: String?
        var typeLine: String?
        var manaCost: String?
        var oracleText: String?
        var flavorText: String?
        var flavorName: String?
        var power: String?
        var toughness: String?
        var loyalty: String?
        var colors: [String]?
        var colorIndicator: [String]?
        var watermark: String?
    }

    // These are only on the card itself if it has just one side.
    private var name: String?
    private var typeLine: String?
    private var manaCost: String?
    private var oracleText: String?
    private var flavorText: String?
    private var flavorName: String?
    private var power: String?
    private var toughness: String?
    private var loyalty: String?
    private var colors: [String]?
    private var colorIndicator: [String]?
    private var watermark: String?
    private var cardFaces: [Face]?

    private(set) var colorIdentity: [String]?
    private(set) var producedMana: [String]?
    private(set) var keywords: [String]?
    /// By Scryfall's names of the formats. The values are the raw values of `CardLegality`.
    private(set) var legalities: [String: String]?
    private(set) var layout: String?
    private(set) var setType: String?
    private(set) var borderColor: String?
    private(set) var frame: String?
    private(set) var frameEffects: [String]?
    private(set) var promoTypes: [String]?
    private(set) var games: [String]?
    private(set) var promo: Bool?
    private(set) var reprint: Bool?
    private(set) var digital: Bool?
    private(set) var oversized: Bool?
    private(set) var fullArt: Bool?
    private(set) var textless: Bool?
    private(set) var booster: Bool?
    private(set) var storySpotlight: Bool?
    private(set) var reserved: Bool?
    private(set) var gameChanger: Bool?

    /// Everything that's on the card, and then what's on each of its sides, if it has several. Any of them can be what a filter
    /// looks for.
    var faces: [Face] {
        let card = Face(
            name: name,
            typeLine: typeLine,
            manaCost: manaCost,
            oracleText: oracleText,
            flavorText: flavorText,
            flavorName: flavorName,
            power: power,
            toughness: toughness,
            loyalty: loyalty,
            colors: colors,
            colorIndicator: colorIndicator,
            watermark: watermark
        )
        return [card] + (cardFaces ?? [])
    }

    /// Just the sides, or the card itself if there aren't several. The card can have what's on both of them together otherwise.
    var sides: [Face] {
        guard let cardFaces, !cardFaces.isEmpty else { return Array(faces.prefix(1)) }
        return cardFaces
    }

    var front: Face? { sides.first }
    var frontTypeLine: String { front?.typeLine ?? "" }
}
