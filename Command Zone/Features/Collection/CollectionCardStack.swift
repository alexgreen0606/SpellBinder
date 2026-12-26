import Foundation

/// A card in the collection, and any copies of it in other places that are shown together with it.
struct CollectionCardStack: Identifiable {
    let card: CollectionCard
    /// Includes `card`.
    var copies: [CollectionCard]

    init(_ card: CollectionCard) {
        self.card = card
        copies = [card]
    }

    var id: UUID { card.uuid }

    var quantity: Int { copies.reduce(0) { $0 + $1.quantity } }

    func details(with prices: CardPrices) -> GradedCardDetails {
        GradedCardDetails(
            setCode: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            treatment: card.finish.name(with: card.foilTreatment),
            price: prices.price(of: card),
            language: copies.allSatisfy { $0.language == card.language } ? card.language : nil,
            quantity: quantity
        )
    }
}
