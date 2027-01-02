import Foundation
import Observation
import SwiftData

/// The latest known prices of the cards in the collection and the lists, how popular they are, and everything else that they
/// can be filtered by.
///
/// Only kept on this device, because syncing every change would be wasteful.
@Observable
final class CardPrices {
    private struct Entry: Codable {
        /// The market price in US dollars of each finish that has one.
        let prices: [CardFinish: Decimal]
        let euroPrices: [CardFinish: Decimal]
        let ticketPrice: Decimal?
        let edhrecRank: Int?
        let pennyRank: Int?
        let date: Date

        init(_ card: ScryfallClient.CardResult) {
            prices = card.prices
            euroPrices = card.euroPrices
            ticketPrice = card.ticketPrice
            edhrecRank = card.facts.edhrecRank
            pennyRank = card.pennyRank
            date = .now
        }

        /// Prices change about once a day.
        var isOutdated: Bool { date.timeIntervalSinceNow < -24 * 60 * 60 }
    }

    private static let fileURL = URL.cachesDirectory.appending(path: "CardPrices.json")

    /// In a file of their own, because they're much larger than the prices, and are only needed for filters.
    private nonisolated static let traitsURL = URL.cachesDirectory.appending(path: "CardTraits.json")

    /// By the printing's ID.
    private var entries: [UUID: Entry]
    /// The same. Only for the user's own cards.
    private var traits: [UUID: CardTraits] = [:]
    /// Whether the saved ones are there.
    @ObservationIgnored private var hasLoadedTraits = false

    init() {
        let data = try? Data(contentsOf: Self.fileURL)
        entries = data.flatMap { try? JSONDecoder().decode([UUID: Entry].self, from: $0) } ?? [:]
    }

    /// What one copy is worth in US dollars, if anyone knows.
    func price(of card: CollectionCard) -> Decimal? {
        entry(of: card)?.prices[card.finish]
    }

    /// The same in euros.
    func euroPrice(of card: CollectionCard) -> Decimal? {
        entry(of: card)?.euroPrices[card.finish]
    }

    /// What it's worth on Magic Online, in event tickets.
    func ticketPrice(of card: CollectionCard) -> Decimal? { entry(of: card)?.ticketPrice }

    /// How many cards are in more Commander decks, plus one.
    func edhrecRank(of card: CollectionCard) -> Int? { entry(of: card)?.edhrecRank }

    /// The same for Penny Dreadful decks.
    func pennyRank(of card: CollectionCard) -> Int? { entry(of: card)?.pennyRank }

    /// Everything that the card can be filtered by.
    func filterable(_ card: CollectionCard) -> FilterableCard {
        FilterableCard(
            traits: traits(of: card),
            colorCodes: card.colorCodes,
            manaValue: card.manaValue,
            power: card.power,
            toughness: card.toughness,
            rarityName: card.rarityName,
            setCode: card.setCode,
            collectorNumber: card.collectorNumber,
            releaseDate: card.releaseDate,
            artist: card.artist,
            finish: card.finish,
            languageCode: card.languageCode,
            dollars: price(of: card),
            euros: euroPrice(of: card),
            tickets: ticketPrice(of: card),
            edhrecRank: edhrecRank(of: card)
        )
    }

    /// Whether the card may not match some filters just because not everything about it has loaded yet.
    func isMissingTraits(of card: CollectionCard) -> Bool {
        card.printingID != nil && traits(of: card) == nil
    }

    private func traits(of card: CollectionCard) -> CardTraits? {
        card.printingID.flatMap { traits[$0] }
    }

    /// The same for each finish of that card's variant that has a price.
    func prices(ofVariant card: CollectionCard) -> [CardFinish: Decimal] {
        entry(of: card)?.prices ?? [:]
    }

    private func entry(of card: CollectionCard) -> Entry? {
        card.printingID.flatMap { entries[$0] }
    }

    /// Loads any prices and traits that are missing or outdated, a batch at a time. Keeps the old ones if that fails.
    func refresh(for cards: [CollectionCard]) async {
        await loadTraits()
        let outdatedIDs = Set(cards.compactMap(\.printingID)).filter { id in
            entries[id]?.isOutdated ?? true || traits[id] == nil
        }
        guard !outdatedIDs.isEmpty else { return }
        defer { saveTraits() }
        var ids = Array(outdatedIDs)[...]
        while !ids.isEmpty {
            let batch = Array(ids.prefix(ScryfallClient.maxIDCount))
            ids = ids.dropFirst(batch.count)
            guard let results = try? await ScryfallClient.cards(ids: batch) else { return }

            update(from: results)
            traits.merge(results.map { ($0.id, $0.traits) }) { $1 }
            if !ids.isEmpty {
                // Scryfall limits how often it can be asked.
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Not when the app starts, because there can be a lot of them.
    private func loadTraits() async {
        guard !hasLoadedTraits else { return }
        let savedTraits = await Self.savedTraits()
        // Another refresh could have been faster.
        traits.merge(savedTraits) { current, _ in current }
        hasLoadedTraits = true
    }

    @concurrent
    private nonisolated static func savedTraits() async -> [UUID: CardTraits] {
        guard let data = try? Data(contentsOf: traitsURL) else { return [:] }
        return (try? JSONDecoder().decode([UUID: CardTraits].self, from: data)) ?? [:]
    }

    private func saveTraits() {
        let traits = traits
        Task.detached(priority: .utility) {
            try? JSONEncoder().encode(traits).write(to: Self.traitsURL, options: .atomic)
        }
    }

    /// Remembers the prices of cards that were just loaded.
    func update(from results: [ScryfallClient.CardResult]) {
        for card in results {
            entries[card.id] = Entry(card)
        }
        try? JSONEncoder().encode(entries).write(to: Self.fileURL, options: .atomic)
    }
}
