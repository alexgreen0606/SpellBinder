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
    private(set) var items: [CardFilterItem]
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

    /// Only with the items that `scope` has, or `nil` if there are none.
    fileprivate func limited(to scope: CardFilterScope) -> CardFilterSection? {
        var section = self
        section.items = items.filter(scope.includes)
        return section.items.isEmpty ? nil : section
    }
}

/// A page of the filter panel, with filters that go together.
enum CardFilterPage: CaseIterable {
    case mana, types, text, stats, formats, sets, prices, frames
    // Not needed as often.
    case art, reprints, availability, properties, lands, tags, syntax

    /// The pages that have any filters in a scope. The ones that aren't `isAdvanced` go first.
    static func pages(in scope: CardFilterScope, isAdvanced: Bool) -> [CardFilterPage] {
        allCases.filter { page in
            page.isAdvanced == isAdvanced
                && !(page.sections(in: scope) + page.advancedSections(in: scope)).isEmpty
        }
    }

    private var isAdvanced: Bool {
        switch self {
        case .mana, .types, .text, .stats, .formats, .sets, .prices, .frames: false
        case .art, .reprints, .availability, .properties, .lands, .tags, .syntax: true
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .mana: "Color & Mana"
        case .types: "Types"
        case .text: "Text & Keywords"
        case .stats: "Stats"
        case .formats: "Formats"
        case .sets: "Sets & Rarity"
        case .prices: "Price & Popularity"
        case .frames: "Frame & Finish"
        case .art: "Art & Flavor"
        case .reprints: "Reprints"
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
        case .prices: "dollarsign.circle"
        case .frames: "sparkles.rectangle.stack"
        case .art: "paintpalette"
        case .reprints: "arrow.trianglehead.2.clockwise.rotate.90"
        case .availability: "globe"
        case .properties: "list.bullet"
        case .lands: "mountain.2"
        case .tags: "tag"
        case .syntax: "chevron.left.forwardslash.chevron.right"
        }
    }

    func sections(in scope: CardFilterScope) -> [CardFilterSection] {
        sections.compactMap { $0.limited(to: scope) }
    }

    /// The ones that aren't needed as often, which go below the others and can be collapsed.
    func advancedSections(in scope: CardFilterScope) -> [CardFilterSection] {
        advancedSections.compactMap { $0.limited(to: scope) }
    }

    private var sections: [CardFilterSection] {
        switch self {
        case .mana:
            [
                CardFilterSection("Color", [.color(.color), .number(.colorCount)]),
                CardFilterSection("Color Identity", [.color(.identity), .number(.identityCount)]),
                CardFilterSection("Mana Cost", [.manaCost]),
                CardFilterSection("Mana Value", [.number(.manaValue)]),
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
                    [.text(.rules), .text(.excludedRules)],
                    footer: "Use quotes to find an exact phrase, and ~ for the card’s own name."
                ),
                CardFilterSection("Keywords", [.choice(.keyword)]),
            ]
        case .stats:
            [CardFilterSection("Stats", [.number(.power), .number(.toughness), .number(.loyalty)])]
        case .formats:
            [CardFilterSection(.legal), CardFilterSection(.deckRole)]
        case .sets:
            [
                CardFilterSection(.rarity),
                CardFilterSection("Sets", [.choice(.set), .number(.collectorNumber)]),
                CardFilterSection("Released", [.number(.year), .releaseDates]),
            ]
        case .prices:
            [
                CardFilterSection("Price", [.number(.usd), .number(.usdFoil)]),
                CardFilterSection(
                    "Popularity Rank",
                    [.number(.commanderRank)],
                    footer: "The most popular card is number 1."
                ),
            ]
        case .frames:
            [.finish, .foilStyle, .border, .frame, .frameEffect].map { CardFilterSection($0) }
        case .art:
            [
                CardFilterSection("Artist", [.text(.artist)], footer: "Use commas to find any of several artists."),
                CardFilterSection("Flavor", [.text(.flavor), .text(.lore)]),
                CardFilterSection(.artwork),
                CardFilterSection("Watermark", [.choice(.watermark)]),
            ]
        case .reprints:
            [
                CardFilterSection("How Often It Was Printed", [.number(.printCount)]),
                CardFilterSection("Other Printings", [.choice(.printedInSet)]),
                CardFilterSection(.printedInRarity),
                CardFilterSection(.printedInGame),
                CardFilterSection(.printedInLanguage),
                CardFilterSection(.new),
            ]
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

    private var advancedSections: [CardFilterSection] {
        switch self {
        case .mana:
            [
                CardFilterSection("Produces Mana", [.color(.produced)]),
                CardFilterSection("Devotion", [.devotion]),
                CardFilterSection(.manaKind),
                CardFilterSection(.manaValueParity),
            ]
        case .text:
            [CardFilterSection("Rules Text With Reminders", [.text(.fullRules)])]
        case .stats:
            [
                CardFilterSection("Total", [.number(.powerAndToughness)]),
                CardFilterSection("Compare", [.statComparison]),
            ]
        case .formats:
            [CardFilterSection(.banned), CardFilterSection(.restricted)]
        case .sets:
            [
                CardFilterSection(.setType),
                CardFilterSection("Block", [.choice(.block)]),
                CardFilterSection(.cube),
            ]
        case .prices:
            [CardFilterSection("Other Currencies", [.number(.eur), .number(.tix)])]
        case .types, .frames, .art, .reprints, .availability, .properties, .lands, .tags, .syntax: []
        }
    }

    /// Every filter that's on any of the pages.
    fileprivate static let allItems = Set(allCases.flatMap { $0.sections + $0.advancedSections }.flatMap(\.items))
}

extension CardFilters {
    /// How many filters do something.
    var activeCount: Int { CardFilterPage.allItems.count(where: isActive) }

    /// Only counts the ones in some sections. One that's in several of them only counts once.
    func activeCount(in sections: [CardFilterSection]) -> Int { Set(sections.flatMap(\.items)).count(where: isActive) }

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
