import Foundation
import Observation
import SwiftData

/// The latest known prices of the cards in the collection and the lists, and how popular they are.
///
/// Only kept on this device, because syncing every change would be wasteful.
@Observable
final class CardPrices {
    private struct Entry: Codable {
        /// The market price in US dollars of each finish that has one.
        let prices: [CardFinish: Decimal]
        /// `nil` if an older version of the app saved this, which didn't know about anything below either.
        let euroPrices: [CardFinish: Decimal]?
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
        var isOutdated: Bool { euroPrices == nil || date.timeIntervalSinceNow < -24 * 60 * 60 }
    }

    private static let fileURL = URL.cachesDirectory.appending(path: "CardPrices.json")

    /// By the printing's ID.
    private var entries: [UUID: Entry]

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
        entry(of: card)?.euroPrices?[card.finish]
    }

    /// What it's worth on Magic Online, in event tickets.
    func ticketPrice(of card: CollectionCard) -> Decimal? { entry(of: card)?.ticketPrice }

    /// How many cards are in more Commander decks, plus one.
    func edhrecRank(of card: CollectionCard) -> Int? { entry(of: card)?.edhrecRank }

    /// The same for Penny Dreadful decks.
    func pennyRank(of card: CollectionCard) -> Int? { entry(of: card)?.pennyRank }

    /// The same for each finish of that card's variant that has a price.
    func prices(ofVariant card: CollectionCard) -> [CardFinish: Decimal] {
        entry(of: card)?.prices ?? [:]
    }

    private func entry(of card: CollectionCard) -> Entry? {
        card.printingID.flatMap { entries[$0] }
    }

    /// What every copy of every card in a node is worth in US dollars, including the ones in nodes inside
    /// it. Leaves out cards without a price, and is `nil` if there's nothing to add up.
    func value(of node: CollectionNode) -> Decimal? {
        let cardValues = (node.cards ?? []).compactMap { card in
            price(of: card).map { $0 * Decimal(card.quantity) }
        }
        let values = cardValues + (node.children ?? []).compactMap(value)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// Loads any prices and details that are missing or outdated, a batch at a time. Keeps the old ones if
    /// that fails.
    func refresh(for cards: [CollectionCard]) async {
        let outdatedCards = cards.filter { card in
            guard let id = card.printingID else { return false }
            return entries[id]?.isOutdated ?? true || card.isMissingDetails
        }
        let cardsByID = Dictionary(grouping: outdatedCards, by: \.printingID)
        var ids = cardsByID.keys.compactMap(\.self)[...]
        while !ids.isEmpty {
            let batch = Array(ids.prefix(ScryfallClient.maxIDCount))
            ids = ids.dropFirst(batch.count)
            guard let results = try? await ScryfallClient.cards(ids: batch) else { return }

            update(from: results)
            for result in results {
                for card in cardsByID[result.id] ?? [] {
                    // It may have been deleted while this was loading.
                    guard card.modelContext != nil, card.isMissingDetails else { continue }
                    card.updateDetails(from: result)
                }
            }
            if !ids.isEmpty {
                // Scryfall limits how often it can be asked.
                try? await Task.sleep(for: .milliseconds(500))
            }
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
