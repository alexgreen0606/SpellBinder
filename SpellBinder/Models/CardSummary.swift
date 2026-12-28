import Foundation

/// What `CardDetailsView` needs to know about the card that it was opened from.
struct CardSummary {
    /// Shared by every printing of the same card.
    let oracleID: UUID?
    let printingID: UUID?
    /// The card's official name, which the printing doesn't always show.
    let name: String
    /// When the printing came out, like `2018-06-08`.
    let releaseDate: String?
    /// `nil` if they haven't loaded, because the collection doesn't store them.
    let facts: CardFacts?
    let links: CardLinks?
}

extension CardSummary {
    init(of card: ScryfallClient.CardResult) {
        self.init(
            oracleID: card.oracleID,
            printingID: card.id,
            name: card.name,
            releaseDate: card.releaseDate,
            facts: card.facts,
            links: card.links
        )
    }

    init(of card: CollectionCard) {
        self.init(
            oracleID: card.oracleID,
            printingID: card.printingID,
            name: card.name,
            releaseDate: card.releaseDate,
            facts: nil,
            links: nil
        )
    }
}
