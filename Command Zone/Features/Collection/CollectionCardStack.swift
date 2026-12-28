import Foundation
import SwiftData

/// A card in the collection, and any other copies of it that are shown together with it.
struct CollectionCardStack: Identifiable {
    let card: CollectionCard
    /// Includes `card`.
    var copies: [CollectionCard]

    init(_ card: CollectionCard) {
        self.card = card
        copies = [card]
    }

    /// Has the copies that were added last first.
    private init(copies: [CollectionCard]) {
        self.copies = copies.sorted { first, second in
            let dates = (first.dateAdded ?? .distantPast, second.dateAdded ?? .distantPast)
            return dates.0 == dates.1 ? first.uuid.uuidString > second.uuid.uuidString : dates.0 > dates.1
        }
        // The oldest one, so that adding more doesn't change the stack's ID.
        card = self.copies[self.copies.count - 1]
    }

    /// Puts copies of the same card together, where the first of them is.
    static func stacks(of cards: [CollectionCard]) -> [CollectionCardStack] {
        var groups: [[CollectionCard]] = []
        var indices: [CollectionCard.CopyID: Int] = [:]
        for card in cards {
            guard let id = card.copyID else {
                groups.append([card])
                continue
            }
            if let index = indices[id] {
                groups[index].append(card)
            } else {
                indices[id] = groups.count
                groups.append([card])
            }
        }
        return groups.map { CollectionCardStack(copies: $0) }
    }

    var id: UUID { card.uuid }

    var quantity: Int { copies.reduce(0) { $0 + $1.quantity } }

    var isInOnePlace: Bool { copies.allSatisfy { $0.container == card.container } }

    var isInOneLanguage: Bool { copies.allSatisfy { $0.language == card.language } }

    /// Every copy.
    var items: CollectionItems {
        CollectionItems(copies: copies.map { CollectionItems.Copies(card: $0, quantity: $0.quantity) })
    }

    /// How many copies to take of each card to get `quantity` in total, starting with the first ones.
    func quantities(upTo quantity: Int) -> [CollectionCard.ID: Int] {
        var remaining = quantity
        var quantities: [CollectionCard.ID: Int] = [:]
        for card in copies where remaining > 0 {
            quantities[card.id] = min(card.quantity, remaining)
            remaining -= card.quantity
        }
        return quantities
    }

    /// The quantity should only show in the place where the copies are kept.
    func details(with prices: CardPrices, showsQuantity: Bool = false) -> GradedCardDetails {
        GradedCardDetails(
            setCode: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            treatment: card.finish.name(with: card.foilTreatment),
            price: prices.price(of: card),
            language: isInOneLanguage ? card.language : nil,
            quantity: showsQuantity ? quantity : 1
        )
    }

    func carouselItem(with prices: CardPrices, showsQuantity: Bool = false) -> CardCarouselItem {
        CardCarouselItem(
            id: id,
            name: card.printedName,
            url: card.imageURL,
            largeURL: card.largeImageURL,
            back: card.back,
            details: details(with: prices, showsQuantity: showsQuantity),
            summary: CardSummary(of: card)
        )
    }
}
