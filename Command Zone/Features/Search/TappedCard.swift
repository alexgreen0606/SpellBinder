import SwiftUI

/// A card on screen and what it looks like, so an animation can pick up from there.
struct TappedCard: Identifiable {
    let card: ScryfallClient.CardResult
    /// Where the `GradedCard` with the card is, in global coordinates. Empty if it isn't there yet.
    var frame: CGRect
    /// The card's image, if it has loaded.
    var image: Image?

    var id: UUID { card.id }
}
