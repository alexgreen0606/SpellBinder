import Foundation

/// What `CardDetailsView` needs to know about the card that it was opened from.
struct CardSummary {
    /// Shared by every printing of the same card.
    let oracleID: UUID?
    let printingID: UUID?
    /// The card's official name, which the printing doesn't always show.
    let name: String
    /// The letters of the card's colors, like `WU`, or `nil` if they're unknown.
    let colorCodes: String?
    /// When the printing came out, like `2018-06-08`.
    let releaseDate: String?
}

extension CardSummary {
    init(of card: ScryfallClient.CardResult) {
        self.init(
            oracleID: card.oracleID,
            printingID: card.id,
            name: card.name,
            colorCodes: card.colorCodes,
            releaseDate: card.releaseDate
        )
    }

    init(of card: CollectionCard) {
        self.init(
            oracleID: card.oracleID,
            printingID: card.printingID,
            name: card.name,
            colorCodes: card.colorCodes,
            releaseDate: card.releaseDate
        )
    }

    /// In their traditional order. Empty if the card is colorless, or `nil` if they're unknown.
    var colors: [ManaColor]? {
        colorCodes.map { codes in
            ManaColor.allCases.filter { codes.contains($0.code) }
        }
    }
}
