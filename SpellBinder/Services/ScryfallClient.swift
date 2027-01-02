import Foundation

/// Talks to the Scryfall API (https://scryfall.com/docs/api).
nonisolated enum ScryfallClient {
    /// Loads everything from Scryfall, including images. Keeps it for as long as the responses allow, which
    /// is 16 hours for searches and a year for images.
    ///
    /// The shared session's cache is too small for a page of results, and for more than about a hundred
    /// images. This one needs its own folder, or the shared one would delete what's in it.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(
            memoryCapacity: 30_000_000,
            diskCapacity: 300_000_000,
            directory: .cachesDirectory.appending(path: "Scryfall")
        )
        return URLSession(configuration: configuration)
    }()

    /// One printing of a card.
    struct CardResult: Decodable, Identifiable, Sendable {
        let id: UUID
        /// The card's official name, shared by every printing.
        let name: String
        /// The name this printing shows, which can differ from the official one: “SpongeBob
        /// SquarePants” is a printing of “Jodah, the Unifier”.
        let printedName: String
        /// Pictures of the front.
        let images: ImageURIs?
        /// Pictures of the back, if it isn't the usual one.
        let backImages: ImageURIs?
        /// Shared by every printing of the same card.
        let oracleID: UUID?
        let setCode: String
        let setName: String
        /// Unique within a set. Usually a number, but can have letters or symbols too.
        let collectorNumber: String
        let language: CardLanguage
        /// When this printing came out, like `2018-06-08`.
        let releaseDate: String
        /// The raw value of a `CardRarity`, unless Scryfall adds another one.
        let rarityName: String
        let manaValue: Double
        /// The letters of the card's colors, like `WU`. Just the front's if both sides have their own.
        let colorCodes: String
        /// The finishes this printing comes in, in the order of `CardFinish.allCases`.
        let finishes: [CardFinish]
        /// Regular, unless the printing doesn't come in that.
        var defaultFinish: CardFinish { finishes.first ?? .regular }
        /// What kind of foil the foil finish is, unless it's the usual one.
        let foilTreatment: FoilTreatment?
        /// The market price in US dollars of each finish that has one.
        let prices: [CardFinish: Decimal]
        /// The same in euros.
        let euroPrices: [CardFinish: Decimal]
        /// The price on Magic Online, in event tickets.
        let ticketPrice: Decimal?
        /// `nil` for cards without any. Counts anything that isn't a number, like `*`, as zero.
        let power: Double?
        let toughness: Double?
        let artist: String?
        /// How many cards are more popular in Penny Dreadful, plus one. `nil` if it isn't ranked.
        let pennyRank: Int?
        let facts: CardFacts
        let links: CardLinks
        /// What's only needed to filter cards without Scryfall.
        let traits: CardTraits

        private enum CodingKeys: String, CodingKey {
            case id, name, flavorName, oracleId, set, setName, collectorNumber, lang, finishes, prices
            case promoTypes, imageUris, cardFaces, releasedAt, rarity, cmc, colors, artist, pennyRank
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let id = try container.decode(UUID.self, forKey: .id)
            let name = try container.decode(String.self, forKey: .name)
            let sides = try container.decodeIfPresent([Side].self, forKey: .cardFaces) ?? []

            self.id = id
            // Both sides of a reversible card have the same name.
            self.name = Self.combinedName(of: sides.map(\.name)) ?? name
            printedName = try container.decodeIfPresent(String.self, forKey: .flavorName)
                ?? Self.combinedName(of: sides.map(\.printedName))
                ?? name
            setCode = try container.decode(String.self, forKey: .set)
            setName = try container.decode(String.self, forKey: .setName)
            collectorNumber = try container.decode(String.self, forKey: .collectorNumber)
            language = CardLanguage(code: try container.decode(String.self, forKey: .lang))
            releaseDate = try container.decode(String.self, forKey: .releasedAt)
            rarityName = try container.decode(String.self, forKey: .rarity)
            // Reversible cards only have a mana value on their faces.
            manaValue = try container.decodeIfPresent(Double.self, forKey: .cmc) ?? sides.first?.cmc ?? 0
            colorCodes = (try container.decodeIfPresent([String].self, forKey: .colors)
                ?? sides.first?.colors ?? []).joined()
            let finishNames = try container.decode([String].self, forKey: .finishes)
            finishes = CardFinish.allCases.filter { finishNames.contains($0.rawValue) }
            foilTreatment = FoilTreatment(
                promoTypes: try container.decodeIfPresent([String].self, forKey: .promoTypes) ?? []
            )
            let prices = try container.decode(Prices.self, forKey: .prices)
            self.prices = prices.byFinish
            euroPrices = prices.eurosByFinish
            ticketPrice = Prices.price(from: prices.tix)
            artist = try container.decodeIfPresent(String.self, forKey: .artist) ?? sides.first?.artist
            pennyRank = try container.decodeIfPresent(Int.self, forKey: .pennyRank)
            let facts = try CardFacts(from: decoder)
            power = facts.faces.first?.power.map(Self.number)
            toughness = facts.faces.first?.toughness.map(Self.number)
            self.facts = facts
            links = try CardLinks(from: decoder)
            traits = try CardTraits(from: decoder)
            // Reversible cards only have an oracle ID on their faces.
            oracleID = try container.decodeIfPresent(UUID.self, forKey: .oracleId)
                ?? sides.first?.oracleId

            // Cards with two physical sides have an image per side instead of a shared one.
            let sharedImages = try container.decodeIfPresent(ImageURIs.self, forKey: .imageUris)
            let sideImages = sides.compactMap(\.imageUris)
            images = sharedImages ?? sideImages.first
            backImages = sharedImages == nil ? sideImages.dropFirst().first : nil
        }

        /// What this printing's version of a finish is called.
        func name(of finish: CardFinish) -> LocalizedStringResource {
            finish.name(with: foilTreatment)
        }

        /// The sides' names joined like in an official name, or just one if they're all the same.
        private static func combinedName(of names: [String]) -> String? {
            guard Set(names).count > 1 else { return names.first }
            return names.joined(separator: " // ")
        }

        /// The number that a power or toughness like `3`, `*`, or `1+*` starts with.
        private static func number(in stat: String) -> Double {
            Double(stat.prefix { $0.isNumber || $0 == "." || $0 == "-" }) ?? 0
        }

        /// Scryfall sends prices as text, or `null` if it doesn't know them.
        private struct Prices: Decodable {
            let usd: String?
            let usdFoil: String?
            let usdEtched: String?
            let eur: String?
            let eurFoil: String?
            let tix: String?

            var byFinish: [CardFinish: Decimal] {
                [.regular: usd, .foil: usdFoil, .etched: usdEtched].compactMapValues(Self.price)
            }

            var eurosByFinish: [CardFinish: Decimal] {
                [.regular: eur, .foil: eurFoil].compactMapValues(Self.price)
            }

            static func price(from text: String?) -> Decimal? {
                text.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
            }
        }

        private struct Side: Decodable {
            let name: String
            let flavorName: String?
            let oracleId: UUID?
            let imageUris: ImageURIs?
            let cmc: Double?
            let colors: [String]?
            let artist: String?

            var printedName: String { flavorName ?? name }
        }
    }

    struct ImageURIs: Decodable, Sendable {
        let small: URL
        let normal: URL
        let large: URL
        /// Just the artwork.
        let artCrop: URL
    }

    struct CardPage: Decodable, Sendable {
        let data: [CardResult]
        /// The next page of results, if there is one.
        let nextPage: URL?
        /// How many results there are on all pages together. `nil` if it isn't from a search.
        var totalCards: Int?
    }

    /// The first page of cards that match `filters` and whose name contains every word in `name`. If the most popular ones go
    /// first, exact matches go before those. Every card matches if there's no name and no filters.
    ///
    /// Only includes cards with at least one of `colors`, or only colorless cards if it's empty.
    /// Includes every card if it's `nil`.
    @concurrent
    static func searchCards(
        named name: String,
        colors: Set<ManaColor>?,
        filters: CardFilters = CardFilters(),
        sorting: CardSorting = .mostPopular
    ) async throws -> CardPage {
        let words = searchWords(in: name)
        // Nothing matches a name that's just punctuation.
        guard !words.isEmpty || name.isEmpty || !filters.terms.isEmpty else {
            return CardPage(data: [], nextPage: nil)
        }

        var terms = words.map { "name:\($0)" }
        if words.isEmpty, filters.terms.isEmpty {
            // Scryfall can't search for nothing. This is true for every card.
            terms.append("manavalue>=0")
        }
        if let colors {
            terms.append(colorFilter(for: colors))
        }
        terms += filters.searchTerms
        let url = searchURL(
            query: terms.joined(separator: " "),
            order: sorting.criterion.scryfallName,
            direction: sorting.direction == .ascending ? "asc" : "desc"
        )
        let page: CardPage
        do {
            page = try await self.page(at: url)
        } catch let error as ResponseError where error.statusCode == 400 {
            // The user can type anything into some filters. Nothing matches if Scryfall doesn't understand any of it.
            return CardPage(data: [], nextPage: nil)
        }
        guard sorting == .mostPopular, !words.isEmpty else { return page }

        let isExactMatch = { (card: CardResult) in
            searchWords(in: card.name) == words || searchWords(in: card.printedName) == words
        }
        return CardPage(
            data: page.data.filter(isExactMatch) + page.data.filter { !isExactMatch($0) },
            nextPage: page.nextPage
        )
    }

    /// The first page of a card's printings, newest first. That's all of them for most cards.
    @concurrent
    static func firstPrintings(oracleID: UUID) async throws -> CardPage {
        let query = "oracleid:\(oracleID.uuidString.lowercased())"
        return try await page(at: searchURL(query: query, order: "released", unique: "prints"))
    }

    /// All of a card's printings, newest first.
    @concurrent
    static func allPrintings(oracleID: UUID) async throws -> [CardResult] {
        var page = try await firstPrintings(oracleID: oracleID)
        var cards = page.data
        // Basic lands have enough printings to need several pages.
        while let nextPage = page.nextPage {
            try await Task.sleep(for: .milliseconds(500))
            page = try await self.page(at: nextPage)
            cards += page.data
        }
        return cards
    }

    /// The card whose name is the most like this one, which can have mistakes. `nil` if there's none, or too many.
    @concurrent
    static func card(namedLike name: String) async throws -> CardResult? {
        let url = URL(string: "https://api.scryfall.com/cards/named")!
            .appending(queryItems: [URLQueryItem(name: "fuzzy", value: name)])
        return try await load(CardResult.self, for: URLRequest(url: url))
    }

    /// The printings of a card with everything that's given, newest first. Just the first page, because only basic lands have
    /// more.
    @concurrent
    static func printings(
        oracleID: UUID,
        setCode: String? = nil,
        number: String? = nil,
        year: String? = nil
    ) async throws -> [CardResult] {
        let filters = [
            "oracleid:\(oracleID.uuidString.lowercased())",
            setCode.map { "set:\"\($0)\"" },
            number.map { "cn:\"\($0)\"" },
            year.map { "year:\($0)" },
        ]
        let query = filters.compactMap(\.self).joined(separator: " ")
        return try await page(at: searchURL(query: query, order: "released", unique: "prints")).data
    }

    /// The languages that a printing comes in: English first, then by name.
    @concurrent
    static func languages(of card: CardResult) async throws -> [CardLanguage] {
        let query = "set:\"\(card.setCode)\" cn:\"\(card.collectorNumber)\" lang:any"
        let page = try await page(at: searchURL(query: query, order: "released", unique: "prints"))
        let languages = Set(page.data.map(\.language)).union([card.language])
        return languages.sorted { first, second in
            if first == .english || second == .english {
                return first == .english && second != .english
            }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
    }

    /// An official explanation of how a card works.
    struct Ruling: Decodable, Sendable {
        /// Like `2018-06-08`.
        let publishedAt: String
        let comment: String

        var date: Date? { ScryfallClient.date(from: publishedAt) }
    }

    /// The rulings for a card, which are the same for each of its printings.
    @concurrent
    static func rulings(printingID: UUID) async throws -> [Ruling] {
        struct RulingList: Decodable {
            let data: [Ruling]
        }

        let url = URL(string: "https://api.scryfall.com/cards")!
            .appending(components: printingID.uuidString.lowercased(), "rulings")
        return try await load(RulingList.self, for: URLRequest(url: url))?.data ?? []
    }

    /// A group of cards that came out together. Tokens, promos, and so on have sets of their own.
    struct CardSet: Decodable, Identifiable, Hashable, Sendable {
        let id: UUID
        let code: String
        let name: String
        /// Like `2018-06-08`.
        let releasedAt: String?
        let cardCount: Int
        /// The code of the main set, for ones that go with another.
        let parentSetCode: String?
        /// The code and name of the block that it's part of, if any.
        let blockCode: String?
        let block: String?
        /// An SVG file.
        let iconSvgUri: URL

        var releaseDate: Date? { releasedAt.flatMap(ScryfallClient.date) }
    }

    /// Every set, including ones that aren't out yet. Newest first.
    @concurrent
    static func allSets() async throws -> [CardSet] {
        struct SetList: Decodable {
            let data: [CardSet]
        }

        let url = URL(string: "https://api.scryfall.com/sets")!
        guard let list = try await load(SetList.self, for: URLRequest(url: url)) else {
            throw URLError(.badServerResponse)
        }
        return list.data
    }

    /// Every value of something that cards can have, like `creature-types`. See https://scryfall.com/docs/api/catalogs.
    @concurrent
    static func catalog(_ name: String) async throws -> [String] {
        struct Catalog: Decodable {
            let data: [String]
        }

        let url = URL(string: "https://api.scryfall.com/catalog")!.appending(component: name)
        guard let catalog = try await load(Catalog.self, for: URLRequest(url: url)) else {
            throw URLError(.badServerResponse)
        }
        return catalog.data
    }

    /// Where to load the first page of a set's cards from, by collector number. Includes tokens and everything else that
    /// searches usually leave out, as long as they match `filters`.
    static func cardsURL(of set: CardSet, filters: CardFilters = CardFilters()) -> URL {
        let query = (["set:\"\(set.code)\""] + filters.terms).joined(separator: " ")
        return searchURL(query: query, order: "set", unique: "prints").appending(queryItems: [
            URLQueryItem(name: "include_extras", value: "true"),
            URLQueryItem(name: "include_variations", value: "true"),
        ])
    }

    /// The icon of a set. `nil` if there's something wrong with the file.
    @concurrent
    static func icon(of set: CardSet) async throws -> SVGIcon? {
        let (data, _) = try await session.data(from: set.iconSvgUri)
        return SVGIcon(data)
    }

    /// What to look up one printing by.
    enum CardIdentifier: Hashable, Encodable, Sendable {
        case id(UUID)
        case number(String, setCode: String)

        private enum CodingKeys: String, CodingKey {
            case id, set
            case collectorNumber = "collector_number"
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .id(let id):
                try container.encode(id.uuidString.lowercased(), forKey: .id)
            case .number(let number, let setCode):
                try container.encode(number, forKey: .collectorNumber)
                try container.encode(setCode, forKey: .set)
            }
        }
    }

    /// The most printings that `cards(matching:)` and `cards(ids:)` can load at once.
    static let maxIDCount = 75

    /// The printings with these IDs, in any order. Leaves out any that don't exist.
    static func cards(ids: some Collection<UUID> & Sendable) async throws -> [CardResult] {
        try await cards(matching: ids.map(CardIdentifier.id))
    }

    /// The printings with these identifiers, in any order. Leaves out any that don't exist.
    @concurrent
    static func cards(matching identifiers: [CardIdentifier]) async throws -> [CardResult] {
        var request = URLRequest(url: URL(string: "https://api.scryfall.com/cards/collection")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["identifiers": identifiers])
        return try await page(for: request).data
    }

    /// Scryfall answered, but not with what was asked for.
    struct ResponseError: Error {
        let statusCode: Int

        /// Whether it was asked too often, and doesn't answer for a while.
        var isRateLimit: Bool { statusCode == 429 }
        /// Whether the same request can still work later.
        var isTemporary: Bool { isRateLimit || statusCode >= 500 }
    }

    @concurrent
    static func page(at url: URL) async throws -> CardPage {
        try await page(for: URLRequest(url: url))
    }

    @concurrent
    private static func page(for request: URLRequest) async throws -> CardPage {
        try await load(CardPage.self, for: request) ?? CardPage(data: [], nextPage: nil)
    }

    /// `nil` if nothing matches.
    @concurrent
    private static func load<Value: Decodable & Sendable>(
        _ type: Value.Type,
        for request: URLRequest
    ) async throws -> Value? {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200:
            break
        case 404:
            // Scryfall reports "no matches" as a 404.
            return nil
        case let statusCode:
            throw ResponseError(statusCode: statusCode ?? 0)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }

    private static func searchURL(
        query: String,
        order: String,
        direction: String = "auto",
        unique: String = "cards"
    ) -> URL {
        URL(string: "https://api.scryfall.com/cards/search")!.appending(queryItems: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "order", value: order),
            URLQueryItem(name: "dir", value: direction),
            URLQueryItem(name: "unique", value: unique),
        ])
    }

    private static func colorFilter(for colors: Set<ManaColor>) -> String {
        guard !colors.isEmpty else { return "color=colorless" }

        let terms = ManaColor.allCases.filter(colors.contains).map { color in
            switch color {
            case .white: "color:w"
            case .blue: "color:u"
            case .black: "color:b"
            case .red: "color:r"
            case .green: "color:g"
            }
        }
        return "(\(terms.joined(separator: " or ")))"
    }

    /// Midnight on a day like `2018-06-08`, in the user's time zone so that it shows as the same day.
    private static func date(from day: String) -> Date? {
        try? Date(day, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    /// Splits a name into plain words so punctuation is never read as Scryfall search syntax.
    static func searchWords(in name: String) -> [String] {
        name.lowercased()
            .filter { $0 != "'" && $0 != "’" }
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}

private nonisolated extension CardSorting.Criterion {
    var scryfallName: String {
        switch self {
        case .name: "name"
        case .releaseDate: "released"
        case .set: "set"
        case .rarity: "rarity"
        case .color: "color"
        case .usd: "usd"
        case .eur: "eur"
        case .tix: "tix"
        case .manaValue: "cmc"
        case .power: "power"
        case .toughness: "toughness"
        case .artist: "artist"
        case .edhrecRank: "edhrec"
        case .pennyRank: "penny"
        case .review: "review"
        }
    }
}
