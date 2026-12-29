import SwiftUI

/// A card on screen and what it looks like, so an animation can pick up from there.
struct TappedCard: Identifiable {
    let card: ScryfallClient.CardResult
    /// Where the card is, or its case if it has one, in global coordinates. Empty if it isn't there yet.
    var frame: CGRect
    /// The card's image, if it has loaded.
    var image: Image?
    /// What its label says. `nil` if it's just the card, without a case.
    var label: GradedCardDetails?

    var id: UUID { card.id }
}
