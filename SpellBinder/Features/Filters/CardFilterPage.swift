import Foundation

/// One control in the filter panel.
enum CardFilterItem: Hashable {
    case color(CardFilters.ColorField)
    case choice(CardFilters.ChoiceField)
    case number(CardFilters.NumberField)
    case text(CardFilters.TextField)
    case manaCost, devotion, statComparison, releaseDates, extras
}

struct CardFilterSection: Hashable {
    let title: String
    let items: [CardFilterItem]
    var footer: String?

    init(_ title: LocalizedStringResource, _ items: [CardFilterItem], footer: LocalizedStringResource? = nil) {
        self.title = String(localized: title)
        self.items = items
        self.footer = footer.map { String(localized: $0) }
    }

    /// For a field that has a section to itself.
    init(_ field: CardFilters.ChoiceField) {
        self.init(field.title, [.choice(field)])
    }
}

/// A page of the filter panel, with filters that go together.
enum CardFilterPage: CaseIterable {
    case mana, types, text, stats, formats, sets, reprints, prices, art, frames, availability, properties, lands, tags
    case syntax

    var title: LocalizedStringResource {
        switch self {
        case .mana: "Color & Mana"
        case .types: "Types"
        case .text: "Text & Keywords"
        case .stats: "Stats"
        case .formats: "Formats"
        case .sets: "Sets & Rarity"
        case .reprints: "Reprints"
        case .prices: "Price & Popularity"
        case .art: "Art & Flavor"
        case .frames: "Frame & Finish"
        case .availability: "Games, Languages & Promos"
        case .properties: "Properties"
        case .lands: "Land Cycles"
        case .tags: "Tags"
        case .syntax: "Scryfall Syntax"
        }
    }

    var systemImage: String {
        switch self {
        case .mana: "drop"
        case .types: "square.grid.2x2"
        case .text: "text.alignleft"
        case .stats: "shield"
        case .formats: "checkmark.seal"
        case .sets: "square.stack"
        case .reprints: "arrow.trianglehead.2.clockwise.rotate.90"
        case .prices: "dollarsign.circle"
        case .art: "paintpalette"
        case .frames: "sparkles.rectangle.stack"
        case .availability: "globe"
        case .properties: "list.bullet"
        case .lands: "mountain.2"
        case .tags: "tag"
        case .syntax: "chevron.left.forwardslash.chevron.right"
        }
    }

    var sections: [CardFilterSection] {
        switch self {
        case .mana:
            [
                CardFilterSection("Color", [.color(.color), .number(.colorCount)]),
                CardFilterSection("Color Identity", [.color(.identity), .number(.identityCount)]),
                CardFilterSection("Mana Cost", [.manaCost]),
                CardFilterSection("Mana Value", [.number(.manaValue), .choice(.manaValueParity)]),
                CardFilterSection("Produces Mana", [.color(.produced)]),
                CardFilterSection("Devotion", [.devotion]),
                CardFilterSection(.manaKind),
            ]
        case .types:
            [
                CardFilterSection("Type", [.choice(.type)]),
                CardFilterSection("Subtype", [.choice(.subtype)]),
                CardFilterSection("Extras", [.extras], footer: "Tokens, emblems, planes, art cards, and more."),
            ]
        case .text:
            [
                CardFilterSection(
                    "Rules Text",
                    [.text(.rules), .text(.excludedRules), .text(.fullRules)],
                    footer: "Use quotes to find an exact phrase, and ~ for the card’s own name."
                ),
                CardFilterSection("Keywords", [.choice(.keyword)]),
            ]
        case .stats:
            [
                CardFilterSection("Stats", [
                    .number(.power), .number(.toughness), .number(.powerAndToughness), .number(.loyalty),
                    .number(.manaValue),
                ]),
                CardFilterSection("Compare", [.statComparison]),
            ]
        case .formats:
            [
                CardFilterSection(.legal),
                CardFilterSection(.deckRole),
                CardFilterSection(.banned),
                CardFilterSection(.restricted),
            ]
        case .sets:
            [
                CardFilterSection(.rarity),
                CardFilterSection("Sets", [.choice(.set), .choice(.block), .number(.collectorNumber)]),
                CardFilterSection("Released", [.number(.year), .releaseDates]),
                CardFilterSection(.setType),
                CardFilterSection(.cube),
            ]
        case .reprints:
            [
                CardFilterSection("How Often It Was Printed", [
                    .number(.printCount), .number(.setCount), .number(.paperPrintCount), .number(.paperSetCount),
                ]),
                CardFilterSection("Other Printings", [.choice(.printedInSet)]),
                CardFilterSection(.printedInRarity),
                CardFilterSection(.printedInGame),
                CardFilterSection(.printedInLanguage),
                CardFilterSection(.new),
            ]
        case .prices:
            [
                CardFilterSection("Price", [.number(.usd), .number(.usdFoil), .number(.eur), .number(.tix)]),
                CardFilterSection(.cheapest),
                CardFilterSection(
                    "Popularity Rank",
                    [.number(.commanderRank)],
                    footer: "The most popular card is number 1."
                ),
            ]
        case .art:
            [
                CardFilterSection("Artist", [.text(.artist)], footer: "Use commas to find any of several artists."),
                CardFilterSection("Flavor", [.text(.flavor), .text(.lore)]),
                CardFilterSection(.artwork),
                CardFilterSection("Watermark", [.choice(.watermark)]),
                CardFilterSection("Number Of", [.number(.artistCount), .number(.illustrationCount)]),
            ]
        case .frames:
            [.finish, .foilStyle, .border, .frame, .frameEffect, .stamp].map { CardFilterSection($0) }
        case .availability:
            [.game, .language, .promo].map { CardFilterSection($0) }
        case .properties:
            [.characteristic, .printing, .layout].map { CardFilterSection($0) }
        case .lands:
            [CardFilterSection(.landCycle)]
        case .tags:
            [
                CardFilterSection(
                    "What It Does",
                    [.text(.functionTags)],
                    footer: "Tags from Scryfall’s Tagger, like removal, ramp, or mana rock. Separate several with commas."
                ),
                CardFilterSection(
                    "What the Art Shows",
                    [.text(.artTags)],
                    footer: "Like squirrel, sword, or full moon. Separate several with commas."
                ),
            ]
        case .syntax:
            [
                CardFilterSection(
                    "Scryfall Syntax",
                    [.text(.syntax)],
                    footer: "Anything you can search for on Scryfall, like “t:elf or t:goblin”. It’s added to your other filters."
                ),
            ]
        }
    }

    fileprivate var items: [CardFilterItem] { sections.flatMap(\.items) }
}

extension CardFilters {
    /// How many filters do something. The ones that are on several pages only count once.
    var activeCount: Int { activeCount(of: Set(CardFilterPage.allCases.flatMap(\.items))) }

    func activeCount(on page: CardFilterPage) -> Int { activeCount(of: Set(page.items)) }

    private func activeCount(of items: Set<CardFilterItem>) -> Int {
        items.count(where: isActive)
    }

    private func isActive(_ item: CardFilterItem) -> Bool {
        switch item {
        case .color(let field): isActive(field)
        case .choice(let field): isActive(field)
        case .number(let field): isActive(field)
        case .text(let field): isActive(field)
        case .manaCost: !manaCost.isEmpty
        case .devotion: devotion.symbol != nil
        case .statComparison: statComparison != nil
        case .releaseDates: earliestRelease != nil || latestRelease != nil
        case .extras: includesExtras
        }
    }
}

extension CardFilters.NumberField {
    var title: LocalizedStringResource {
        switch self {
        case .manaValue: "Mana Value"
        case .power: "Power"
        case .toughness: "Toughness"
        case .powerAndToughness: "Power + Toughness"
        case .loyalty: "Loyalty"
        case .colorCount, .identityCount: "Number of Colors"
        case .usd: "Dollars"
        case .usdFoil: "Dollars, Foil"
        case .eur: "Euros"
        case .tix: "Tickets"
        case .collectorNumber: "Card Number"
        case .year: "Year"
        case .printCount: "Printings"
        case .setCount: "Sets"
        case .paperPrintCount: "Paper Printings"
        case .paperSetCount: "Paper Sets"
        case .artistCount: "Artists"
        case .illustrationCount: "Illustrations"
        case .commanderRank: "Commander"
        }
    }
}

extension CardFilters.TextField {
    var prompt: LocalizedStringResource {
        switch self {
        case .rules: "Contains"
        case .excludedRules: "Doesn’t Contain"
        case .fullRules: "Contains, With Reminder Text"
        case .flavor: "Flavor Text"
        case .lore: "Characters & Lore"
        case .artist: "Artist Name"
        case .functionTags, .artTags: "Tags"
        case .syntax: "Search Terms"
        }
    }
}
