import Foundation

/// A card to compare with filters, along with what a copy of it is like.
nonisolated struct FilterableCard: Sendable {
    /// `nil` until they've loaded. Then the card only matches filters that don't need them.
    var traits: CardTraits?
    /// The letters of the card's colors, like `WU`. Empty if it's colorless.
    var colorCodes: String?
    var manaValue: Double?
    var power: Double?
    var toughness: Double?
    var rarityName: String?
    var setCode = ""
    var collectorNumber = ""
    /// Like `2018-06-08`.
    var releaseDate: String?
    var artist: String?
    var finish = CardFinish.regular
    var languageCode = CardLanguage.english.code
    /// What the copy is worth in its own finish.
    var dollars: Decimal?
    var euros: Decimal?
    var tickets: Decimal?
    /// How many cards are in more Commander decks, plus one.
    var edhrecRank: Int?
}

/// Finds out which cards match filters without asking Scryfall, for the user's own ones. Gives the same answers.
///
/// Ignores filters that need to know about more than the card itself. `CardFilterScope` leaves those out of the filter panel.
nonisolated struct CardFilterMatcher {
    fileprivate typealias Test = (FilterableCard) -> Bool

    private let tests: [Test]

    init(_ filters: CardFilters) {
        var tests: [Test] = CardFilters.ColorField.allCases.compactMap { field in
            let filter = filters[field]
            guard !filter.colors.isEmpty else { return nil }
            return { card in
                Self.colors(for: field, of: card).contains { Self.matches(filter, codes: $0, field: field) }
            }
        }
        if !filters.manaCost.isEmpty {
            let cost = ManaCost(filters.manaCost.text)
            tests.append { card in
                Self.manaCosts(of: card).contains { Self.compare($0, filters.manaCost.match, cost) }
            }
        }
        if let symbol = filters.devotion.symbol {
            let colors = Set(symbol.split(separator: "/").map(String.init))
            tests.append { Self.devotion(to: colors, of: $0) >= filters.devotion.count }
        }
        if let comparison = filters.statComparison {
            tests.append { Self.matches(comparison, card: $0) }
        }
        if let day = filters.earliestRelease.map(CardFilters.day) {
            tests.append { $0.releaseDate.map { $0 >= day } ?? false }
        }
        if let day = filters.latestRelease.map(CardFilters.day) {
            tests.append { $0.releaseDate.map { $0 <= day } ?? false }
        }
        tests += CardFilters.ChoiceField.allCases.compactMap { Self.test(for: $0, filters: filters) }
        tests += CardFilters.NumberField.allCases.compactMap { Self.test(for: $0, filter: filters[$0]) }
        tests += CardFilters.TextField.allCases.compactMap { Self.test(for: $0, text: filters[$0]) }
        self.tests = tests
    }

    func matches(_ card: FilterableCard) -> Bool {
        tests.allSatisfy { $0(card) }
    }
}

// MARK: - Colors and mana

private nonisolated extension CardFilterMatcher {
    /// Several if each side has its own. Empty if nobody knows.
    static func colors(for field: CardFilters.ColorField, of card: FilterableCard) -> [Set<String>] {
        switch field {
        case .color:
            card.traits.map { $0.faces.compactMap(\.colors).map(Set.init) }
                ?? card.colorCodes.map { [Set($0.map(String.init))] } ?? []
        case .identity: card.traits.map { [Set($0.colorIdentity ?? [])] } ?? []
        case .produced: card.traits.map { [Set($0.producedMana ?? [])] } ?? []
        }
    }

    static func matches(_ filter: CardFilters.ColorFilter, codes: Set<String>, field: CardFilters.ColorField) -> Bool {
        if filter.colors == [CardFilters.ColorFilter.colorless], !field.allowsColorlessWithColors {
            return codes.isEmpty
        }
        return switch filter.match {
        case .all: codes.isSuperset(of: filter.colors)
        case .any: !codes.isDisjoint(with: filter.colors)
        case .exactly: codes == filter.colors
        case .atMost: codes.isSubset(of: filter.colors) && (field != .produced || !codes.isEmpty)
        }
    }

    /// How often each symbol is in a cost.
    struct ManaCost {
        var generic = 0
        var symbols: [String: Int] = [:]

        init(_ text: String) {
            for symbol in CardFilterMatcher.symbols(in: text) {
                if let number = Int(symbol) {
                    generic += number
                } else {
                    symbols[symbol, default: 0] += 1
                }
            }
        }

        func isPart(of other: ManaCost) -> Bool {
            generic <= other.generic && symbols.allSatisfy { $0.value <= other.symbols[$0.key] ?? 0 }
        }
    }

    /// The codes between the braces.
    static func symbols(in text: String) -> [String] {
        text.split(separator: "{").compactMap { part in
            part.firstIndex(of: "}").map { String(part[..<$0]) }
        }
    }

    /// The ones of each side that has one. Just an empty one for lands and so on.
    static func manaCosts(of card: FilterableCard) -> [ManaCost] {
        guard let traits = card.traits else { return [] }
        let costs = traits.sides.compactMap(\.manaCost).filter { !$0.isEmpty }
        return (costs.isEmpty ? [""] : costs).map(ManaCost.init)
    }

    static func compare(_ cost: ManaCost, _ match: CardFilters.ManaCostFilter.Match, _ other: ManaCost) -> Bool {
        switch match {
        case .atLeast: other.isPart(of: cost)
        case .atMost: cost.isPart(of: other)
        case .exactly: other.isPart(of: cost) && cost.isPart(of: other)
        }
    }

    /// How many symbols with any of these colors there are in the cost of a permanent.
    static func devotion(to colors: Set<String>, of card: FilterableCard) -> Int {
        (card.traits?.faces ?? []).map { face in
            guard let typeLine = face.typeLine, isPermanent(typeLine) else { return 0 }
            return symbols(in: face.manaCost ?? "").count { symbol in
                !colors.isDisjoint(with: symbol.split(separator: "/").map(String.init))
            }
        }
        .max() ?? 0
    }
}

// MARK: - Numbers

private nonisolated extension CardFilterMatcher {
    static func test(for field: CardFilters.NumberField, filter: CardFilters.NumberFilter) -> Test? {
        let minimum = filter.minimumValue
        let maximum = filter.maximumValue
        guard minimum != nil || maximum != nil else { return nil }
        return { card in
            values(of: field, card: card).contains { value in
                minimum.map { value >= $0 } ?? true && maximum.map { value <= $0 } ?? true
            }
        }
    }

    /// Empty if the card doesn't have any. Several if each side has its own.
    static func values(of field: CardFilters.NumberField, card: FilterableCard) -> [Decimal] {
        switch field {
        case .manaValue: numbers(card.manaValue)
        case .power: stats(.power, of: card)
        case .toughness: stats(.toughness, of: card)
        case .powerAndToughness:
            // Unlike for the others, Scryfall only looks at the front for this.
            [card.traits?.front].compactMap { face in
                guard let power = number(face?.power), let toughness = number(face?.toughness) else { return nil }
                return power + toughness
            }
        case .loyalty: stats(.loyalty, of: card)
        case .colorCount: colors(for: .color, of: card).map { Decimal($0.count) }
        case .identityCount: card.traits.map { [Decimal($0.colorIdentity?.count ?? 0)] } ?? []
        case .usd: [card.dollars].compactMap(\.self)
        case .eur: [card.euros].compactMap(\.self)
        case .tix: [card.tickets].compactMap(\.self)
        case .collectorNumber: [number(card.collectorNumber.filter(\.isNumber))].compactMap(\.self)
        case .year: [number(card.releaseDate?.split(separator: "-").first.map(String.init))].compactMap(\.self)
        case .commanderRank: card.edhrecRank.map { [Decimal($0)] } ?? []
        case .usdFoil, .printCount: []
        }
    }

    static func stats(_ stat: CardFilters.StatComparison.Stat, of card: FilterableCard) -> [Decimal] {
        switch stat {
        case .manaValue: numbers(card.manaValue)
        case .loyalty: faces(of: card).compactMap { number($0.loyalty) }
        case .power: card.traits == nil ? numbers(card.power) : faces(of: card).compactMap { number($0.power) }
        case .toughness: card.traits == nil ? numbers(card.toughness) : faces(of: card).compactMap { number($0.toughness) }
        }
    }

    static func faces(of card: FilterableCard) -> [CardTraits.Face] { card.traits?.faces ?? [] }

    static func numbers(_ value: Double?) -> [Decimal] { value.map { [Decimal($0)] } ?? [] }

    /// The number that a power or toughness like `3`, `*`, or `1+*` starts with. Anything that isn't a number counts as zero.
    static func number(_ text: String?) -> Decimal? {
        guard let text, !text.isEmpty else { return nil }
        let digits = text.prefix { $0.isNumber || $0 == "." || $0 == "-" }
        return Decimal(string: String(digits), locale: Locale(identifier: "en_US_POSIX")) ?? 0
    }

    static func matches(_ comparison: CardFilters.StatComparison, card: FilterableCard) -> Bool {
        let firsts = stats(comparison.first, of: card)
        let seconds = stats(comparison.second, of: card)
        // Each side has its own power and toughness, but there's just one mana value for both.
        let pairs = firsts.count == seconds.count
            ? Array(zip(firsts, seconds))
            : firsts.flatMap { first in seconds.map { (first, $0) } }
        return pairs.contains { first, second in
            switch comparison.relation {
            case .more: first > second
            case .atLeast: first >= second
            case .equal: first == second
            case .different: first != second
            case .atMost: first <= second
            case .less: first < second
            }
        }
    }
}

// MARK: - Choices

private nonisolated extension CardFilterMatcher {
    static func test(for field: CardFilters.ChoiceField, filters: CardFilters) -> Test? {
        let states = filters[field].states
        guard !states.isEmpty else { return nil }
        let included = states.filter { $0.value == .included }.map(\.key)
        let excluded = states.filter { $0.value == .excluded }.map(\.key)
        let needsAll = filters.needsAll(field)
        return { card in
            guard !excluded.contains(where: { has($0, in: field, card: card) ?? true }) else { return false }
            let has = { (value: String) in has(value, in: field, card: card) ?? false }
            return included.isEmpty || (needsAll ? included.allSatisfy(has) : included.contains(where: has))
        }
    }

    /// `nil` if nobody knows, so that the card doesn't match either way.
    static func has(_ value: String, in field: CardFilters.ChoiceField, card: FilterableCard) -> Bool? {
        switch field {
        // What the copy is like, and not everything that its printing comes in.
        case .finish: return card.finish.rawValue == value
        case .language: return card.languageCode == value
        case .set: return card.setCode == value
        case .rarity: return card.rarityName == value
        case .manaValueParity:
            return card.manaValue.map { $0.truncatingRemainder(dividingBy: 2) == (value == "even" ? 0 : 1) }
        default: break
        }
        guard let traits = card.traits else { return nil }
        return switch field {
        case .type: traits.faces.contains { hasWords(value, in: $0.typeLine ?? "") }
        case .subtype: subtypeTexts(of: traits).contains { hasWords(value, in: $0) }
        case .keyword: traits.keywords?.contains { $0.caseInsensitiveCompare(value) == .orderedSame } ?? false
        case .manaKind: hasManaKind(value, traits: traits)
        case .legal: ["legal", "restricted"].contains(traits.legalities?[value])
        case .banned: traits.legalities?[value] == "banned"
        case .restricted: traits.legalities?[value] == "restricted"
        case .deckRole: hasRole(value, traits: traits)
        case .setType: traits.setType == value
        case .watermark: traits.faces.contains { $0.watermark == value }
        case .artwork:
            traits.faces.contains { face in
                switch value {
                case "flavor": face.flavorText != nil
                case "flavorname": face.flavorName != nil
                default: face.watermark != nil
                }
            }
        case .border: traits.borderColor == value
        case .frame: traits.frame == value
        case .frameEffect: traits.frameEffects?.contains(value) ?? false
        // Scryfall only knows this about the printing, but it's only the foil copies that have a special kind of foil.
        case .foilStyle:
            (traits.promoTypes?.contains(value) ?? false)
                && (card.finish != .regular || FoilTreatment(rawValue: value) == nil)
        case .game: traits.games?.contains(value) ?? false
        case .promo: value == "promo" ? traits.promo ?? false : traits.promoTypes?.contains(value) ?? false
        case .layout: hasLayout(value, traits: traits)
        case .characteristic: hasCharacteristic(value, card: card, traits: traits)
        case .printing: isPrinting(value, traits: traits)
        default: nil
        }
    }

    /// Whether there are words in a type line, and not just as a part of others like in “Planeswalker”.
    static func hasWords(_ words: String, in typeLine: String) -> Bool {
        var start = typeLine.startIndex
        while let range = typeLine.range(of: words, options: .caseInsensitive, range: start..<typeLine.endIndex) {
            let isStart = range.lowerBound == typeLine.startIndex
                || !typeLine[typeLine.index(before: range.lowerBound)].isLetter
            let isEnd = range.upperBound == typeLine.endIndex || !typeLine[range.upperBound].isLetter
            if isStart, isEnd { return true }
            start = range.upperBound
        }
        return false
    }

    /// The type lines, and what the card says about other types that it has, like “is also a Cleric, Rogue, Warrior, and Wizard”.
    static func subtypeTexts(of traits: CardTraits) -> [String] {
        traits.faces.compactMap(\.typeLine) + traits.faces.compactMap { face in
            face.oracleText?.firstMatch(of: /is also an? [^.]*/).map { String($0.output) }
        }
    }

    static func isPermanent(_ typeLine: String) -> Bool {
        ["Artifact", "Battle", "Creature", "Enchantment", "Land", "Planeswalker"].contains { hasWords($0, in: typeLine) }
    }

    static func hasManaKind(_ value: String, traits: CardTraits) -> Bool {
        switch value {
        case "hybrid":
            traits.faces.contains { face in
                symbols(in: face.manaCost ?? "").contains { symbol in
                    symbol.split(separator: "/").filter { $0 != "P" }.count > 1
                }
            }
        case "phyrexian":
            traits.faces.contains { "\($0.manaCost ?? "")\($0.oracleText ?? "")".contains("/P}") }
        default: traits.faces.contains { $0.colorIndicator != nil }
        }
    }

    static func hasRole(_ value: String, traits: CardTraits) -> Bool {
        let keywords = traits.keywords ?? []
        switch value {
        case "commander": return canBeCommander(traits)
        case "companion": return keywords.contains("Companion")
        case "oathbreaker":
            return hasWords("Planeswalker", in: traits.frontTypeLine) && traits.legalities?["oathbreaker"] == "legal"
        case "partner":
            return !Set(keywords).isDisjoint(with: [
                "Partner", "Partner with", "Friends forever", "Choose a background", "Doctor's companion",
            ])
        default: return false
        }
    }

    /// Legendary creatures, vehicles, and so on, and any other card that says so.
    static func canBeCommander(_ traits: CardTraits) -> Bool {
        // Two cards that melded together aren't a card of their own.
        let isMeldResult = traits.layout == "meld" && (traits.front?.manaCost ?? "").isEmpty
        guard traits.legalities?["commander"] != "banned", !isMeldResult else { return false }
        // The second one is for Grist, which is a creature anywhere but on the battlefield.
        let phrases = ["can be your commander", "isn't on the battlefield, it's a"]
        if traits.faces.contains(where: { face in phrases.contains { face.oracleText?.contains($0) ?? false } }) { return true }
        guard let front = traits.front, let typeLine = front.typeLine, hasWords("Legendary", in: typeLine) else { return false }
        return hasWords("Creature", in: typeLine) || hasWords("Background", in: typeLine)
            || (front.power != nil && ["Vehicle", "Spacecraft"].contains { hasWords($0, in: typeLine) })
    }

    static func hasLayout(_ value: String, traits: CardTraits) -> Bool {
        let layout = traits.layout ?? ""
        return switch value {
        case "dfc":
            ["transform", "modal_dfc", "reversible_card", "double_faced_token", "art_series"].contains(layout)
        case "mdfc": layout == "modal_dfc"
        case "reversible": layout == "reversible_card"
        case "artseries": layout == "art_series"
        default: layout == value
        }
    }

    static func hasCharacteristic(_ value: String, card: FilterableCard, traits: CardTraits) -> Bool {
        let typeLines = traits.faces.compactMap(\.typeLine)
        let hasAny = { (words: [String]) in
            subtypeTexts(of: traits).contains { text in words.contains { hasWords($0, in: text) } }
        }
        return switch value {
        case "permanent": typeLines.contains(where: isPermanent)
        case "historic": hasAny(["Artifact", "Legendary", "Saga"])
        case "vanilla":
            traits.sides.contains { hasWords("Creature", in: $0.typeLine ?? "") && ($0.oracleText ?? "").isEmpty }
        case "bear": card.manaValue == 2 && traits.front?.power == "2" && traits.front?.toughness == "2"
        case "party": hasAny(["Cleric", "Rogue", "Warrior", "Wizard"])
        case "outlaw": hasAny(["Assassin", "Mercenary", "Pirate", "Rogue", "Warlock"])
        case "gamechanger": traits.gameChanger ?? false
        case "reserved": traits.reserved ?? false
        case "universesbeyond": traits.promoTypes?.contains("universesbeyond") ?? false
        default: false
        }
    }

    static func isPrinting(_ value: String, traits: CardTraits) -> Bool {
        switch value {
        case "reprint": traits.reprint ?? false
        case "fullart": traits.fullArt ?? false
        case "textless": traits.textless ?? false
        case "booster": traits.booster ?? false
        case "boosterfun": traits.promoTypes?.contains("boosterfun") ?? false
        case "spotlight": traits.storySpotlight ?? false
        case "oversized": traits.oversized ?? false
        case "digital": traits.digital ?? false
        default: false
        }
    }
}

// MARK: - Text

private nonisolated extension CardFilterMatcher {
    static func test(for field: CardFilters.TextField, text: String) -> Test? {
        let phrases = field.phrases(in: text).map(Phrase.init)
        guard !phrases.isEmpty else { return nil }
        switch field {
        case .rules:
            return { card in
                let texts = rulesTexts(of: card, hasReminders: false)
                return phrases.allSatisfy { $0.isIn(texts) }
            }
        case .excludedRules:
            return { card in
                guard card.traits != nil else { return false }
                let texts = rulesTexts(of: card, hasReminders: false)
                return !phrases.contains { $0.isIn(texts) }
            }
        case .fullRules:
            return { card in
                let texts = rulesTexts(of: card, hasReminders: true)
                return phrases.allSatisfy { $0.isIn(texts) }
            }
        case .flavor:
            return { card in
                let texts = faces(of: card).compactMap(\.flavorText)
                return phrases.allSatisfy { $0.isIn(texts) }
            }
        case .artist:
            // Any of them is enough.
            return { card in phrases.contains { $0.isIn([card.artist ?? ""]) } }
        case .lore, .functionTags, .artTags, .syntax:
            return nil
        }
    }

    /// Something to look for, which is a regular expression if it's between slashes.
    struct Phrase {
        private let text: String
        private let pattern: NSRegularExpression?
        private let isPattern: Bool

        init(_ text: String) {
            isPattern = text.count > 2 && text.hasPrefix("/") && text.hasSuffix("/")
            self.text = text
            // Nothing matches one that doesn't make sense.
            pattern = isPattern
                ? try? NSRegularExpression(
                    pattern: String(text.dropFirst().dropLast()),
                    options: [.caseInsensitive, .anchorsMatchLines]
                )
                : nil
        }

        func isIn(_ texts: [String]) -> Bool {
            texts.contains { other in
                if isPattern {
                    return pattern?.firstMatch(in: other, range: NSRange(other.startIndex..., in: other)) != nil
                }
                return other.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    /// Each text as it is, and again with a `~` wherever the card is talking about itself.
    static func rulesTexts(of card: FilterableCard, hasReminders: Bool) -> [String] {
        faces(of: card).flatMap { face -> [String] in
            guard var text = face.oracleText, !text.isEmpty else { return [] }
            if !hasReminders {
                text = text.replacing(/\s?\([^)]*\)/, with: "")
            }
            var ownText = text
            if let name = face.name {
                ownText = ownText.replacing(name, with: "~")
                // Legendary cards often leave out their title, like “Carth” for “Carth the Lion”.
                if hasWords("Legendary", in: face.typeLine ?? ""),
                   let shortName = name.split(separator: /(?:,| the | of )/).first, shortName.count < name.count {
                    ownText = ownText.replacing(shortName, with: "~")
                }
            }
            ownText = ownText.replacing(
                /\b[Tt]his (?:creature|artifact|enchantment|land|spell|card|token|Aura|Equipment|Vehicle|Saga|permanent)(?![a-z])/,
                with: "~"
            )
            return [text, ownText]
        }
    }
}
