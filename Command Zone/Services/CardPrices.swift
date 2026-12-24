import Foundation
import Observation
import SwiftData

/// The latest known prices of the cards in the collection.
///
/// Only kept on this device, because syncing every change in price would be wasteful.
@Observable
final class CardPrices {
    private struct Entry: Codable {
        /// The market price in US dollars of each finish that has one.
        let prices: [CardFinish: Decimal]
        let date: Date

        /// Prices change about once a day.
        var isOutdated: Bool { date.timeIntervalSinceNow < -24 * 60 * 60 }
    }

    private static let fileURL = URL.cachesDirectory.appending(path: "CardPrices.json")

    /// By the printing's ID.
    private var entries: [UUID: Entry]

    init() {
        let data = try? Data(contentsOf: Self.fileURL)
        entries = data.flatMap { try? JSONDecoder().decode([UUID: Entry].self, from: $0) } ?? [:]
    }

    /// Whether the card's prices have ever loaded.
    func isKnown(_ card: CollectionCard) -> Bool {
        card.printingID.flatMap { entries[$0] } != nil
    }

    /// What one copy is worth in US dollars, if anyone knows.
    func price(of card: CollectionCard) -> Decimal? {
        card.printingID.flatMap { entries[$0] }?.prices[card.finish]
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

    /// Loads any prices and images that are missing or outdated, a batch at a time. Keeps the old ones if
    /// that fails.
    func refresh(for cards: [CollectionCard]) async {
        let outdatedCards = cards.filter { card in
            guard let id = card.printingID else { return false }
            return entries[id]?.isOutdated ?? true || card.isMissingImages
        }
        let cardsByID = Dictionary(grouping: outdatedCards, by: \.printingID)
        var ids = cardsByID.keys.compactMap(\.self)[...]
        while !ids.isEmpty {
            let batch = Array(ids.prefix(ScryfallClient.maxIDCount))
            ids = ids.dropFirst(batch.count)
            guard let results = try? await ScryfallClient.cards(ids: batch) else { return }

            update(from: results)
            for result in results {
                for card in cardsByID[result.id] ?? [] where card.isMissingImages && !card.isDeleted {
                    card.updateImages(from: result)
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
            entries[card.id] = Entry(prices: card.prices, date: .now)
        }
        try? JSONEncoder().encode(entries).write(to: Self.fileURL, options: .atomic)
    }
}
