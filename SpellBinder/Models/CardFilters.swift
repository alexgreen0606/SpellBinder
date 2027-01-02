import Foundation

/// Everything that cards can be filtered by, with the same capabilities as a search on Scryfall.
///
/// See https://scryfall.com/docs/syntax for what the search terms mean.
nonisolated struct CardFilters: Hashable, Sendable {
    /// Leaves out the ones without a value, so that equal filters are always `==`.
    private(set) var colors: [ColorField: ColorFilter] = [:]
    private(set) var choices: [ChoiceField: ChoiceFilter] = [:]
    private(set) var numbers: [NumberField: NumberFilter] = [:]
    private(set) var texts: [TextField: String] = [:]
    var manaCost = ManaCostFilter()
    var devotion = DevotionFilter()
    var statComparison: StatComparison?
    /// The first and last day that a printing can have come out on.
    var earliestRelease: Date?
    var latestRelease: Date?
    /// Whether to include tokens, emblems, planes, art cards, and so on.
    var includesExtras = false

    subscript(field: ColorField) -> ColorFilter {
        get { colors[field] ?? ColorFilter(match: field.defaultMatch) }
        set { colors[field] = newValue.colors.isEmpty ? nil : newValue }
    }

    subscript(field: ChoiceField) -> ChoiceFilter {
        get { choices[field] ?? ChoiceFilter() }
        set { choices[field] = newValue == ChoiceFilter() ? nil : newValue }
    }

    subscript(field: NumberField) -> NumberFilter {
        get { numbers[field] ?? NumberFilter() }
        set { numbers[field] = newValue == NumberFilter() ? nil : newValue }
    }

    subscript(field: TextField) -> String {
        get { texts[field] ?? "" }
        set { texts[field] = newValue.isEmpty ? nil : newValue }
    }
}

// MARK: - Colors

extension CardFilters {
    nonisolated enum ColorField: CaseIterable, Sendable {
        case color, identity, produced

        fileprivate var key: String {
            switch self {
            case .color: "color"
            case .identity: "id"
            case .produced: "produces"
            }
        }

        /// An identity is usually for a deck, which can't have cards with other colors.
        fileprivate var defaultMatch: ColorFilter.Match { self == .identity ? .atMost : .all }
        /// Whether colorless is something of its own, instead of not having any colors.
        var allowsColorlessWithColors: Bool { self == .produced }
    }

    nonisolated struct ColorFilter: Hashable, Sendable {
        enum Match: CaseIterable, Sendable {
            case all, any, exactly, atMost

            var name: LocalizedStringResource {
                switch self {
                case .all: "All of These"
                case .any: "Any of These"
                case .exactly: "Exactly These"
                case .atMost: "At Most These"
                }
            }
        }

        static let colorless = "C"
        /// Every code there is, in order.
        static let codes = ManaColor.allCases.map(\.code) + [colorless]

        /// The codes of the selected ones.
        private(set) var colors: Set<String> = []
        var match: Match

        fileprivate init(match: Match) {
            self.match = match
        }

        mutating func toggle(_ code: String, in field: ColorField) {
            if colors.remove(code) != nil { return }
            if !field.allowsColorlessWithColors {
                // No card can be both.
                if code == Self.colorless {
                    colors = []
                } else {
                    colors.remove(Self.colorless)
                }
            }
            colors.insert(code)
        }

        fileprivate func term(for field: ColorField) -> String? {
            let codes = Self.codes.filter(colors.contains).map { $0.lowercased() }
            guard !codes.isEmpty else { return nil }
            if colors == [Self.colorless], !field.allowsColorlessWithColors {
                return "\(field.key)=c"
            }
            let all = codes.joined()
            return switch match {
            case .all: "\(field.key)>=\(all)"
            case .any: CardFilters.anyOf(codes.map { "\(field.key)>=\($0)" })
            case .exactly: "\(field.key)=\(all)"
            case .atMost: "\(field.key)<=\(all)"
            }
        }
    }
}

// MARK: - Mana

extension CardFilters {
    nonisolated struct ManaCostFilter: Hashable, Sendable {
        enum Match: CaseIterable, Sendable {
            case atLeast, exactly, atMost

            var name: LocalizedStringResource {
                switch self {
                case .atLeast: "Contains"
                case .exactly: "Is Exactly"
                case .atMost: "Is at Most"
                }
            }
        }

        /// The codes of every symbol that can be in a cost, besides numbers.
        static let symbols: [String] = {
            let colors = ["W", "U", "B", "R", "G"]
            // In the order that they're printed in.
            let pairs = ["W/U", "W/B", "U/B", "U/R", "B/R", "B/G", "R/G", "R/W", "G/W", "G/U"]
            return colors + ["C", "S", "X", "Y", "Z"]
                + pairs
                + colors.map { "\($0)/P" }
                + colors.map { "2/\($0)" }
                + colors.map { "C/\($0)" }
                + pairs.map { "\($0)/P" }
        }()
        /// The ones that a card can have a devotion to.
        static let devotionSymbols = Array(symbols.prefix(5)) + symbols[10..<20]

        /// How much mana of any color it has.
        var genericMana = 0
        /// The codes of the other symbols, in the order they were added.
        var symbols: [String] = []
        var match = Match.atLeast

        var isEmpty: Bool { genericMana == 0 && symbols.isEmpty }

        /// Like `{2}{W}{W}`.
        var text: String {
            (genericMana > 0 ? "{\(genericMana)}" : "") + symbols.map { "{\($0)}" }.joined()
        }

        mutating func removeLast() {
            if symbols.popLast() == nil {
                genericMana = 0
            }
        }

        fileprivate var term: String? {
            guard !isEmpty else { return nil }
            let comparison = switch match {
            case .atLeast: ">="
            case .exactly: "="
            case .atMost: "<="
            }
            return "mana\(comparison)\(text)"
        }
    }

    /// How many symbols of a color the costs of a permanent have at least.
    nonisolated struct DevotionFilter: Hashable, Sendable {
        static let range = 1...10

        /// The code of a color, or of two with a slash between them. `nil` for any devotion.
        var symbol: String?
        var count = 1

        fileprivate var term: String? {
            symbol.map { "devotion>=\(String(repeating: "{\($0)}", count: count))" }
        }
    }
}

// MARK: - Choices

extension CardFilters {
    /// Which of a field's options cards have to have, and which they can't.
    nonisolated struct ChoiceFilter: Hashable, Sendable {
        enum State: Sendable {
            case included, excluded
        }

        private(set) var states: [String: State] = [:]
        /// Whether cards need every included option, or just one. `nil` for what's usual for the field.
        var needsAll: Bool?

        /// Goes from neither to included, then excluded, and back.
        mutating func advance(_ value: String) {
            states[value] = switch states[value] {
            case nil: .included
            case .included: .excluded
            case .excluded: nil
            }
        }

        fileprivate func terms(for field: ChoiceField) -> [String] {
            // Sorted, so that the same filters always lead to the same URL, which may be cached.
            let values = states.keys.sorted()
            let included = values.filter { states[$0] == .included }.map(field.term)
            let excluded = values.filter { states[$0] == .excluded }.map { "-\(field.term(for: $0))" }
            if needsAll ?? field.needsAllByDefault {
                return included + excluded
            }
            return (included.isEmpty ? [] : [CardFilters.anyOf(included)]) + excluded
        }
    }

    /// Something that cards have one or several of, out of a list of options.
    nonisolated enum ChoiceField: CaseIterable, Sendable {
        case type, subtype, keyword
        case manaValueParity, manaKind
        case legal, banned, restricted, deckRole
        case rarity, set, block, setType, cube, printedInSet, printedInRarity, printedInGame, printedInLanguage
        case watermark, artwork
        case border, frame, frameEffect, finish, foilStyle
        case game, language, promo
        case layout, characteristic, printing, new
        case landCycle

        fileprivate var key: String {
            switch self {
            case .type, .subtype: "type"
            case .keyword: "keyword"
            case .manaValueParity: "manavalue"
            case .legal: "legal"
            case .banned: "banned"
            case .restricted: "restricted"
            case .rarity: "rarity"
            case .set: "set"
            case .block: "block"
            case .setType: "settype"
            case .cube: "cube"
            case .printedInSet, .printedInRarity, .printedInGame, .printedInLanguage: "in"
            case .watermark: "watermark"
            case .artwork: "has"
            case .border: "border"
            case .frame, .frameEffect: "frame"
            case .game: "game"
            case .language: "lang"
            case .new: "new"
            case .manaKind, .deckRole, .finish, .foilStyle, .promo, .layout, .characteristic, .printing, .landCycle: "is"
            }
        }

        /// Whether choosing several options means that cards need all of them. Not for ones that a card only has one of.
        fileprivate var needsAllByDefault: Bool {
            switch self {
            case .type, .keyword, .manaKind, .legal, .banned, .artwork, .game, .characteristic, .printing, .new,
                 .printedInSet, .printedInRarity, .printedInGame, .printedInLanguage: true
            default: false
            }
        }

        /// Whether the user can choose between needing all options or just one.
        var canMatchAnyOrAll: Bool {
            switch self {
            case .type, .subtype, .keyword: true
            default: false
            }
        }

        /// Whether an option is about things that aren't regular cards. Scryfall leaves most of them out unless it's asked to
        /// include extras.
        fileprivate func isExtra(_ value: String) -> Bool {
            switch self {
            case .type: ["ongoing", "boss", "event", "hero", "dungeon", "conspiracy"].contains(value)
            case .setType:
                ["vanguard", "minigame", "token", "memorabilia", "planechase", "archenemy"].contains(value)
            default: false
            }
        }

        fileprivate func term(for value: String) -> String {
            // Some properties are about having something, and others about being something.
            if let separator = value.firstIndex(of: ":") {
                return "\(value[..<separator]):\(CardFilters.quoted(value[value.index(after: separator)...]))"
            }
            return "\(key):\(CardFilters.quoted(value))"
        }
    }

    nonisolated func needsAll(_ field: ChoiceField) -> Bool {
        self[field].needsAll ?? field.needsAllByDefault
    }
}

// MARK: - Numbers

extension CardFilters {
    nonisolated enum NumberField: CaseIterable, Sendable {
        case manaValue, power, toughness, powerAndToughness, loyalty
        case colorCount, identityCount
        case usd, usdFoil, eur, tix
        case collectorNumber, year, printCount
        case commanderRank

        fileprivate var key: String {
            switch self {
            case .manaValue: "manavalue"
            case .power: "power"
            case .toughness: "toughness"
            case .powerAndToughness: "powtou"
            case .loyalty: "loyalty"
            case .colorCount: "color"
            case .identityCount: "id"
            case .usd: "usd"
            case .usdFoil: "usdfoil"
            case .eur: "eur"
            case .tix: "tix"
            case .collectorNumber: "cn"
            case .year: "year"
            case .printCount: "prints"
            case .commanderRank: "edhrec"
            }
        }

        var allowsFractions: Bool {
            switch self {
            case .manaValue, .usd, .usdFoil, .eur, .tix: true
            default: false
            }
        }
    }

    /// The lowest and highest number that cards can have, as typed by the user.
    nonisolated struct NumberFilter: Hashable, Sendable {
        var minimum = ""
        var maximum = ""

        /// `nil` if there's none, or if it isn't a number.
        var minimumValue: Decimal? { Self.number(in: minimum) }
        var maximumValue: Decimal? { Self.number(in: maximum) }

        fileprivate func terms(for field: NumberField) -> [String] {
            let minimum = minimumValue
            let maximum = maximumValue
            if let minimum, minimum == maximum {
                return ["\(field.key)=\(minimum)"]
            }
            return [minimum.map { "\(field.key)>=\($0)" }, maximum.map { "\(field.key)<=\($0)" }].compactMap(\.self)
        }

        /// The user's keyboard may have a comma instead of a point.
        private static func number(in text: String) -> Decimal? {
            Decimal(
                string: text.trimmingCharacters(in: .whitespaces).replacing(",", with: "."),
                locale: Locale(identifier: "en_US_POSIX")
            )
        }
    }

    /// How two of a card's own numbers compare.
    nonisolated struct StatComparison: Hashable, Sendable {
        enum Stat: String, CaseIterable, Sendable {
            // The raw values are Scryfall's names.
            case power, toughness, loyalty
            case manaValue = "manavalue"

            var name: LocalizedStringResource {
                switch self {
                case .power: "Power"
                case .toughness: "Toughness"
                case .loyalty: "Loyalty"
                case .manaValue: "Mana Value"
                }
            }
        }

        enum Relation: String, CaseIterable, Sendable {
            // The raw values are Scryfall's symbols.
            case more = ">"
            case atLeast = ">="
            case equal = "="
            case different = "!="
            case atMost = "<="
            case less = "<"

            var name: LocalizedStringResource {
                switch self {
                case .more: "More Than"
                case .atLeast: "At Least"
                case .equal: "Equal To"
                case .different: "Not Equal To"
                case .atMost: "At Most"
                case .less: "Less Than"
                }
            }
        }

        var first = Stat.power
        var relation = Relation.more
        var second = Stat.toughness

        fileprivate var term: String { "\(first.rawValue)\(relation.rawValue)\(second.rawValue)" }
    }
}

// MARK: - Text

extension CardFilters {
    nonisolated enum TextField: CaseIterable, Sendable {
        case rules, excludedRules, fullRules
        case flavor, lore, artist
        case functionTags, artTags
        /// Anything in Scryfall's own syntax.
        case syntax

        fileprivate func terms(for text: String) -> [String] {
            // A regular expression already has slashes around it.
            let phrases = phrases(in: text).map { Self.isPattern($0) ? $0 : CardFilters.quoted($0) }
            guard !phrases.isEmpty else { return [] }
            return switch self {
            case .rules: phrases.map { "oracle:\($0)" }
            case .excludedRules: phrases.map { "-oracle:\($0)" }
            case .fullRules: phrases.map { "fulloracle:\($0)" }
            case .flavor: phrases.map { "flavor:\($0)" }
            case .lore: phrases.map { "lore:\($0)" }
            case .artist: [CardFilters.anyOf(phrases.map { "artist:\($0)" })]
            case .functionTags: phrases.map { "function:\($0)" }
            case .artTags: phrases.map { "art:\($0)" }
            // In parentheses, so that an “or” doesn't include the other filters.
            case .syntax: ["(\(Self.straightened(text)))"]
            }
        }

        /// The separate things to look for in what the user typed.
        func phrases(in text: String) -> [String] {
            let text = Self.straightened(text)
            guard !text.isEmpty else { return [] }
            switch self {
            case .rules, .excludedRules, .fullRules, .flavor, .lore:
                // Each word, or several if they're in quotes. The whole text if it's a regular expression.
                return Self.isPattern(text)
                    ? [text]
                    : text.matches(of: /"([^"]+)"?|[^\s"]+/).map { String($0.output.1 ?? $0.output.0) }
            case .artist, .functionTags, .artTags:
                return text.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            case .syntax:
                return [text]
            }
        }

        /// Like `/draw \d cards/`.
        private static func isPattern(_ text: String) -> Bool {
            text.count > 2 && text.hasPrefix("/") && text.hasSuffix("/")
        }

        /// The keyboard types curly quotes, which don't mean anything to Scryfall.
        private static func straightened(_ text: String) -> String {
            text
                .replacing(/[“”„]/, with: "\"")
                .replacing(/[‘’]/, with: "'")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

// MARK: - Searching

nonisolated extension CardFilters {
    /// What cards have to match, in Scryfall's syntax. Empty if every card does.
    var terms: [String] {
        var terms = ColorField.allCases.compactMap { self[$0].term(for: $0) }
        terms += [manaCost.term, devotion.term, statComparison?.term].compactMap(\.self)
        terms += ChoiceField.allCases.flatMap { self[$0].terms(for: $0) }
        terms += NumberField.allCases.flatMap { self[$0].terms(for: $0) }
        terms += earliestRelease.map { ["date>=\(Self.day(of: $0))"] } ?? []
        terms += latestRelease.map { ["date<=\(Self.day(of: $0))"] } ?? []
        terms += TextField.allCases.flatMap { $0.terms(for: self[$0]) }
        return terms
    }

    /// The same, along with whether to include extras. Scryfall can't search for just those.
    var searchTerms: [String] {
        let includesExtras = self.includesExtras || ChoiceField.allCases.contains { field in
            self[field].states.contains { $0.value == .included && field.isExtra($0.key) }
        }
        return includesExtras ? terms + ["include:extras"] : terms
    }

    /// These without anything the user types, to notice when something else changes.
    var withoutTypedValues: CardFilters {
        var filters = self
        filters.numbers = [:]
        filters.texts = [:]
        return filters
    }

    // Whether each filter does something. Text that doesn't make sense, like a number without digits, doesn't.
    func isActive(_ field: ColorField) -> Bool { colors[field] != nil }
    func isActive(_ field: ChoiceField) -> Bool { !self[field].states.isEmpty }
    func isActive(_ field: NumberField) -> Bool { !self[field].terms(for: field).isEmpty }
    func isActive(_ field: TextField) -> Bool { !field.terms(for: self[field]).isEmpty }

    /// Like `2018-06-08`, in the user's time zone because that's what they chose it in.
    static func day(of date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    fileprivate static func anyOf(_ terms: [String]) -> String {
        terms.count == 1 ? terms[0] : "(\(terms.joined(separator: " or ")))"
    }

    /// Keeps punctuation from being read as search syntax. Leaves other text alone, because not everything can have quotes.
    fileprivate static func quoted(_ text: some StringProtocol) -> String {
        guard text.contains(where: { !$0.isLetter && !$0.isNumber && $0 != "_" }) else { return String(text) }
        return "\"\(String(text).replacing("\"", with: ""))\""
    }
}
