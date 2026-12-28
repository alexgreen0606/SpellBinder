import Foundation

/// The back of a card that has another picture there instead of the usual back.
struct CardBack {
    let printingID: UUID
    let url: URL
    /// A sharper version of the image at `url`.
    let largeURL: URL?
}

extension ScryfallClient.CardResult {
    /// `nil` if it's the same as on most cards.
    var back: CardBack? {
        backImages.map { CardBack(printingID: id, url: $0.normal, largeURL: $0.large) }
    }
}

extension CollectionCard {
    /// `nil` if it's the same as on most cards, or if that isn't known yet.
    var back: CardBack? {
        guard let printingID, let backImageURL else { return nil }
        return CardBack(printingID: printingID, url: backImageURL, largeURL: largeBackImageURL)
    }
}
