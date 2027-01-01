import Foundation

private typealias Option = CardFilterOption

/// Something that can be chosen for a `CardFilters.ChoiceField`.
nonisolated struct CardFilterOption: Identifiable, Hashable, Sendable {
    /// What Scryfall calls it.
    let value: String
    let name: String
    /// Has an icon to show next to the name.
    var set: ScryfallClient.CardSet?

    var id: String { value }

    init(_ value: String, _ name: LocalizedStringResource) {
        self.value = value
        self.name = String(localized: name)
    }

    init(_ value: String, verbatim name: String, set: ScryfallClient.CardSet? = nil) {
        self.value = value
        self.name = name
        self.set = set
    }
}

extension CardFilters.ChoiceField {
    var title: LocalizedStringResource {
        switch self {
        case .type: "Type"
        case .subtype: "Subtypes"
        case .keyword: "Keywords"
        case .manaValueParity: "Odd or Even Mana Value"
        case .manaKind: "Symbols"
        case .legal: "Legal In"
        case .banned: "Banned In"
        case .restricted: "Restricted In"
        case .deckRole: "Can Be Used As"
        case .rarity: "Rarity"
        case .set: "Set"
        case .block: "Block"
        case .setType: "Kind of Set"
        case .cube: "Cube"
        case .printedInSet: "Also Printed in Set"
        case .printedInRarity: "Ever Printed at Rarity"
        case .printedInGame: "Ever Released In"
        case .printedInLanguage: "Ever Printed in Language"
        case .cheapest: "Cheapest Printing In"
        case .watermark: "Watermark"
        case .artwork: "Has"
        case .border: "Border"
        case .frame: "Frame"
        case .frameEffect: "Frame Effect"
        case .stamp: "Security Stamp"
        case .finish: "Finish"
        case .foilStyle: "Special Treatment"
        case .game: "Available In"
        case .language: "Language"
        case .promo: "Promo"
        case .layout: "Layout"
        case .characteristic: "Card"
        case .printing: "Printing"
        case .new: "First Printing With New"
        case .landCycle: "Land Cycle"
        }
    }

    /// Whether there are too many options to show all at once. They're loaded from Scryfall.
    var hasManyOptions: Bool {
        switch self {
        case .subtype, .keyword, .set, .block, .printedInSet, .watermark: true
        default: false
        }
    }

    /// Every option, unless there are many.
    var options: [CardFilterOption] {
        switch self {
        case .subtype, .keyword, .set, .block, .printedInSet, .watermark: []
        case .type: Self.types
        case .manaValueParity: [Option("even", "Even"), Option("odd", "Odd")]
        case .manaKind:
            [
                Option("hybrid", "Hybrid Mana"),
                Option("phyrexian", "Phyrexian Mana"),
                Option("has:indicator", "Color Indicator"),
            ]
        case .legal, .banned: Self.formats
        case .restricted:
            [Option("vintage", "Vintage"), Option("oldschool", "Old School"), Option("timeless", "Timeless")]
        case .deckRole: Self.deckRoles
        case .rarity, .printedInRarity: CardRarity.allCases.map { Option($0.rawValue, $0.name) }
        case .setType: Self.setTypes
        case .cube: Self.cubes
        case .game, .printedInGame: [Option("paper", "Paper"), Option("arena", "Arena"), Option("mtgo", "Magic Online")]
        case .language:
            [Option("any", "Any Language")] + Self.languages
        case .printedInLanguage: Self.languages
        case .cheapest: [Option("usd", "Dollars"), Option("eur", "Euros"), Option("tix", "Tickets")]
        case .artwork:
            [
                Option("flavor", "Flavor Text"),
                Option("flavorname", "Alternate Name"),
                Option("watermark", "Watermark"),
            ]
        case .border:
            [
                Option("black", "Black"),
                Option("white", "White"),
                Option("borderless", "Borderless"),
                Option("silver", "Silver"),
                // Scryfall’s name for the ones of World Championship decks.
                Option("yellow", "Gold"),
            ]
        case .frame:
            [
                Option("1993", verbatim: "1993"),
                Option("1997", verbatim: "1997"),
                Option("2003", verbatim: "2003"),
                Option("2015", verbatim: "2015"),
                Option("future", "Future"),
            ]
        case .frameEffect: Self.frameEffects
        case .stamp:
            [
                Option("oval", "Oval"),
                Option("triangle", "Triangle"),
                Option("acorn", "Acorn"),
                Option("arena", "Arena"),
                Option("circle", "Circle"),
                Option("heart", "Heart"),
            ]
        case .finish:
            [
                Option("nonfoil", "Regular"),
                Option("foil", "Foil"),
                Option("etched", "Etched Foil"),
                Option("glossy", "Glossy"),
            ]
        case .foilStyle: Self.foilStyles
        case .promo: Self.promos
        case .layout: Self.layouts
        case .characteristic: Self.characteristics
        case .printing: Self.printings
        case .new:
            [
                Option("rarity", "Rarity"),
                Option("art", "Artwork"),
                Option("artist", "Artist"),
                Option("flavor", "Flavor Text"),
                Option("frame", "Frame"),
                Option("language", "Language"),
            ]
        case .landCycle: Self.landCycles
        }
    }
}

// MARK: - Loaded options

extension CardFilters.ChoiceField {
    /// The options that have loaded, so that they're there right away the next time.
    private static var loadedOptions: [Self: [CardFilterOption]] = [:]

    var loadedOptions: [CardFilterOption]? { Self.loadedOptions[self] }

    func loadOptions() async throws -> [CardFilterOption] {
        if let options = loadedOptions { return options }
        let options = switch self {
        case .subtype:
            try await Self.options(inCatalogs: [
                "creature-types", "planeswalker-types", "land-types", "artifact-types", "enchantment-types",
                "spell-types", "battle-types",
            ])
        case .keyword:
            try await Self.options(inCatalogs: ["keyword-abilities", "keyword-actions", "ability-words"])
        case .watermark:
            try await Self.options(inCatalogs: ["watermarks"]) { Self.watermarkNames[$0] ?? $0.capitalized }
        case .set, .printedInSet:
            try await ScryfallClient.allSets().map { CardFilterOption($0.code, verbatim: $0.name, set: $0) }
        case .block:
            Self.blocks(of: try await ScryfallClient.allSets())
        default: self.options
        }
        Self.loadedOptions[self] = options
        return options
    }

    private static func options(
        inCatalogs catalogs: [String],
        name: (String) -> String = { $0 }
    ) async throws -> [CardFilterOption] {
        var values: Set<String> = []
        for catalog in catalogs {
            values.formUnion(try await ScryfallClient.catalog(catalog))
        }
        return values
            .map { CardFilterOption($0, verbatim: name($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Newest first.
    private static func blocks(of sets: [ScryfallClient.CardSet]) -> [CardFilterOption] {
        var codes: Set<String> = []
        return sets.compactMap { set in
            guard let code = set.blockCode, let name = set.block, codes.insert(code).inserted else { return nil }
            return CardFilterOption(code, verbatim: name)
        }
    }

    /// The ones that need more than a capital letter.
    private static let watermarkNames = [
        "agentsofsneak": "Agents of S.N.E.A.K.",
        "airnomads": "Air Nomads",
        "colorpie": "Color Pie",
        "corocoro": "CoroCoro",
        "crossbreedlabs": "Crossbreed Labs",
        "cutiemark": "Cutie Mark",
        "d&d": "Dungeons & Dragons",
        "dci": "DCI",
        "dengekimaoh": "Dengeki Maoh",
        "earthkingdom": "Earth Kingdom",
        "firenation": "Fire Nation",
        "fnm": "Friday Night Magic",
        "goblinexplosioneers": "Goblin Explosioneers",
        "grandprix": "Grand Prix",
        "herospath": "Hero’s Path",
        "japanjunior": "Japan Junior",
        "judgeacademy": "Judge Academy",
        "juniorapac": "Junior APAC",
        "junioreurope": "Junior Europe",
        "leagueofdastardlydoom": "League of Dastardly Doom",
        "magicfest": "MagicFest",
        "mps": "MPS",
        "mtg": "MTG",
        "mtg10": "MTG 10",
        "mtg15": "MTG 15",
        "orderofthewidget": "Order of the Widget",
        "protour": "Pro Tour",
        "trumpkatsumai": "Trump Katsumai",
        "watertribe": "Water Tribe",
        "wotc": "Wizards of the Coast",
        "wpn": "Wizards Play Network",
    ]
}

// MARK: - Fixed options

private extension CardFilters.ChoiceField {
    static let types: [CardFilterOption] = [
        Option("creature", "Creature"),
        Option("instant", "Instant"),
        Option("sorcery", "Sorcery"),
        Option("artifact", "Artifact"),
        Option("enchantment", "Enchantment"),
        Option("planeswalker", "Planeswalker"),
        Option("land", "Land"),
        Option("battle", "Battle"),
        Option("legendary", "Legendary"),
        Option("basic", "Basic"),
        Option("snow", "Snow"),
        Option("world", "World"),
        Option("kindred", "Kindred"),
        Option("token", "Token"),
        Option("emblem", "Emblem"),
        Option("conspiracy", "Conspiracy"),
        Option("dungeon", "Dungeon"),
        Option("plane", "Plane"),
        Option("phenomenon", "Phenomenon"),
        Option("scheme", "Scheme"),
        Option("ongoing", "Ongoing"),
        Option("vanguard", "Vanguard"),
        Option("elite", "Elite"),
        Option("hero", "Hero"),
        Option("boss", "Boss"),
        Option("event", "Event"),
    ]

    static let formats: [CardFilterOption] = [
        Option("standard", "Standard"),
        Option("pioneer", "Pioneer"),
        Option("modern", "Modern"),
        Option("legacy", "Legacy"),
        Option("vintage", "Vintage"),
        Option("commander", "Commander"),
        Option("pauper", "Pauper"),
        Option("alchemy", "Alchemy"),
        Option("historic", "Historic"),
        Option("timeless", "Timeless"),
        Option("brawl", "Brawl"),
        Option("standardbrawl", "Standard Brawl"),
        Option("competitivebrawl", "Competitive Brawl"),
        Option("gladiator", "Gladiator"),
        Option("oathbreaker", "Oathbreaker"),
        Option("paupercommander", "Pauper Commander"),
        Option("duel", "Duel Commander"),
        Option("predh", "PreDH"),
        Option("penny", "Penny Dreadful"),
        Option("premodern", "Premodern"),
        Option("oldschool", "Old School"),
        Option("tlr", "TLR"),
        Option("future", "Future Standard"),
    ]

    static let deckRoles: [CardFilterOption] = [
        Option("commander", "Commander"),
        Option("partner", "Partner"),
        Option("companion", "Companion"),
        Option("brawler", "Brawl Commander"),
        Option("oathbreaker", "Oathbreaker"),
        Option("paupercommander", "Pauper Commander"),
        Option("duelcommander", "Duel Commander"),
    ]

    static let setTypes: [CardFilterOption] = [
        Option("expansion", "Expansion"),
        Option("core", "Core Set"),
        Option("masters", "Masters"),
        Option("draft_innovation", "Draft Innovation"),
        Option("commander", "Commander"),
        Option("eternal", "Eternal"),
        Option("alchemy", "Alchemy"),
        Option("masterpiece", "Masterpiece"),
        Option("funny", "Funny"),
        Option("starter", "Starter"),
        Option("box", "Box"),
        Option("promo", "Promo"),
        Option("duel_deck", "Duel Deck"),
        Option("premium_deck", "Premium Deck"),
        Option("from_the_vault", "From the Vault"),
        Option("spellbook", "Spellbook"),
        Option("arsenal", "Arsenal"),
        Option("planechase", "Planechase"),
        Option("archenemy", "Archenemy"),
        Option("vanguard", "Vanguard"),
        Option("treasure_chest", "Treasure Chest"),
        Option("token", "Token"),
        Option("memorabilia", "Memorabilia"),
        Option("minigame", "Minigame"),
    ]

    static let cubes: [CardFilterOption] = [
        Option("vintage", "Vintage"),
        Option("legacy", "Legacy"),
        Option("modern", "Modern"),
        Option("arena", "Arena"),
        Option("chromatic", "Chromatic"),
        Option("grixis", "Grixis"),
        Option("twisted", "Twisted Color Pie"),
        Option("protour", "Pro Tour"),
        Option("uncommon", "Uncommon"),
        Option("april", "April Fools"),
        Option("chuck", "Chuck’s"),
        Option("amaz", "Amaz’s"),
        Option("tinkerer", "Tinkerer’s"),
        Option("livethedream", "Live the Dream"),
    ]

    static let languages = [
        "en", "es", "fr", "de", "it", "pt", "ja", "ko", "ru", "zhs", "zht", "he", "la", "grc", "ar", "sa", "ph", "qya",
        "tlh",
    ]
    .map { CardFilterOption($0, verbatim: CardLanguage(code: $0).name) }

    static let frameEffects: [CardFilterOption] = [
        Option("showcase", "Showcase"),
        Option("extendedart", "Extended Art"),
        Option("inverted", "Inverted"),
        Option("etched", "Etched"),
        Option("legendary", "Legendary"),
        Option("enchantment", "Enchantment"),
        Option("snow", "Snow"),
        Option("colorshifted", "Colorshifted"),
        Option("devoid", "Devoid"),
        Option("miracle", "Miracle"),
        Option("tombstone", "Tombstone"),
        Option("draft", "Draft"),
        Option("companion", "Companion"),
        Option("lesson", "Lesson"),
        Option("spree", "Spree"),
        Option("shatteredglass", "Shattered Glass"),
        Option("sunmoondfc", "Sun & Moon"),
        Option("mooneldrazidfc", "Moon & Eldrazi"),
        Option("waxingandwaningmoondfc", "Waxing & Waning Moon"),
        Option("compasslanddfc", "Compass & Land"),
        Option("originpwdfc", "Planeswalker Origin"),
        Option("convertdfc", "Convert"),
        Option("fandfc", "Fan"),
        Option("upsidedowndfc", "Upside Down"),
    ]

    static let foilStyles: [CardFilterOption] = [
        Option("surgefoil", "Surge Foil"),
        Option("galaxyfoil", "Galaxy Foil"),
        Option("halofoil", "Halo Foil"),
        Option("ripplefoil", "Ripple Foil"),
        Option("rainbowfoil", "Rainbow Foil"),
        Option("doublerainbow", "Double Rainbow Foil"),
        Option("confettifoil", "Confetti Foil"),
        Option("fracturefoil", "Fracture Foil"),
        Option("manafoil", "Mana Foil"),
        Option("raisedfoil", "Raised Foil"),
        Option("silverfoil", "Silver Foil"),
        Option("stepandcompleat", "Step-and-Compleat Foil"),
        Option("oilslick", "Oil Slick"),
        Option("textured", "Textured"),
        Option("gilded", "Gilded"),
        Option("neonink", "Neon Ink"),
        Option("invisibleink", "Invisible Ink"),
        Option("embossed", "Embossed"),
        Option("serialized", "Serialized"),
    ]

    static let promos: [CardFilterOption] = [
        Option("promo", "Any Promo"),
        Option("prerelease", "Prerelease"),
        Option("promopack", "Promo Pack"),
        Option("release", "Release Event"),
        Option("buyabox", "Buy a Box"),
        Option("bundle", "Bundle"),
        Option("giftbox", "Gift Box"),
        Option("boxtopper", "Box Topper"),
        Option("fnm", "Friday Night Magic"),
        Option("gameday", "Game Day"),
        Option("draftweekend", "Draft Weekend"),
        Option("league", "League"),
        Option("arenaleague", "Arena League"),
        Option("tourney", "Tournament"),
        Option("event", "Event"),
        Option("convention", "Convention"),
        Option("instore", "In Store"),
        Option("wizardsplaynetwork", "Wizards Play Network"),
        Option("premiereshop", "Premiere Shop"),
        Option("judgegift", "Judge Gift"),
        Option("playerrewards", "Player Rewards"),
        Option("playpromo", "Play Promo"),
        Option("setpromo", "Set Promo"),
        Option("mediainsert", "Media Insert"),
        Option("resale", "Resale"),
        Option("intropack", "Intro Pack"),
        Option("starterdeck", "Starter Deck"),
        Option("planeswalkerdeck", "Planeswalker Deck"),
        Option("brawldeck", "Brawl Deck"),
        Option("sldbonus", "Secret Lair Bonus"),
        Option("datestamped", "Date Stamped"),
        Option("stamped", "Stamped"),
        Option("poster", "Poster"),
        Option("scroll", "Scroll"),
        Option("concept", "Concept"),
        Option("dossier", "Dossier"),
        Option("vault", "Vault"),
        Option("magnified", "Magnified"),
        Option("portrait", "Portrait"),
        Option("moonlitland", "Moonlit Land"),
        Option("ampersand", "Ampersand"),
        Option("schinesealtart", "Chinese Alternate Art"),
        Option("thick", "Thick"),
    ]

    static let layouts: [CardFilterOption] = [
        Option("dfc", "Double-Faced"),
        Option("transform", "Transforming"),
        Option("mdfc", "Modal Double-Faced"),
        Option("meld", "Meld"),
        Option("split", "Split"),
        Option("flip", "Flip"),
        Option("adventure", "Adventure"),
        Option("prepare", "Prepare"),
        Option("class", "Class"),
        Option("leveler", "Leveler"),
        Option("reversible", "Reversible"),
        Option("planar", "Planar"),
        Option("vanguard", "Vanguard"),
        Option("token", "Token"),
        Option("artseries", "Art Series"),
    ]

    static let characteristics: [CardFilterOption] = [
        Option("spell", "Spell"),
        Option("permanent", "Permanent"),
        Option("historic", "Historic"),
        Option("modal", "Modal"),
        Option("etb", "Enters Ability"),
        Option("vanilla", "Vanilla"),
        Option("frenchvanilla", "French Vanilla"),
        Option("bear", "Bear"),
        Option("party", "Party"),
        Option("outlaw", "Outlaw"),
        Option("gamechanger", "Game Changer"),
        Option("reserved", "Reserved List"),
        Option("universesbeyond", "Universes Beyond"),
        Option("funny", "Funny"),
        Option("alchemy", "Alchemy"),
    ]

    static let printings: [CardFilterOption] = [
        Option("reprint", "Reprint"),
        Option("unique", "Only Printing"),
        Option("default", "Regular Frame"),
        Option("atypical", "Special Frame"),
        Option("fullart", "Full Art"),
        Option("textless", "Textless"),
        Option("booster", "In Boosters"),
        Option("boosterfun", "Booster Fun"),
        Option("masterpiece", "Masterpiece"),
        Option("spotlight", "Story Spotlight"),
        Option("scryfallpreview", "Scryfall Preview"),
        Option("oversized", "Oversized"),
        Option("digital", "Digital Only"),
        Option("hires", "High-Resolution Scan"),
    ]

    static let landCycles: [CardFilterOption] = [
        Option("fetchland", "Fetch Lands"),
        Option("shockland", "Shock Lands"),
        Option("dual", "Original Dual Lands"),
        Option("surveilland", "Surveil Lands"),
        Option("vergeland", "Verge Lands"),
        Option("triome", "Triomes"),
        Option("checkland", "Check Lands"),
        Option("fastland", "Fast Lands"),
        Option("slowland", "Slow Lands"),
        Option("painland", "Pain Lands"),
        Option("filterland", "Filter Lands"),
        Option("bondland", "Bond Lands"),
        Option("battleland", "Battle Lands"),
        Option("pathway", "Pathways"),
        Option("creatureland", "Creature Lands"),
        Option("canopyland", "Canopy Lands"),
        Option("shadowland", "Shadow Lands"),
        Option("snarl", "Snarls"),
        Option("scryland", "Scry Lands"),
        Option("gainland", "Gain Lands"),
        Option("bounceland", "Bounce Lands"),
        Option("bikeland", "Two-Color Cycling Lands"),
        Option("tricycleland", "Three-Color Cycling Lands"),
        Option("triland", "Tri Lands"),
        Option("storageland", "Storage Lands"),
    ]
}
