import SwiftUI

/// A card on screen and what it looks like, so an animation can pick up from there.
struct TappedCard: Identifiable {
    let card: ScryfallClient.CardResult
    /// Where the `GradedCard` with the card is, in global coordinates.
    var frame: CGRect
    /// The card's image, if it has loaded.
    var image: Image?

    var id: UUID { card.id }
}

extension View {
    /// Shows a large version of a card over the whole screen while `tappedCard` isn't `nil`.
    ///
    /// The large card animates itself, so set `tappedCard` with animations disabled. Hide the original,
    /// but not its case, while `isSourceHidden` is `true`, so it looks like the same card moved.
    ///
    /// Swiping to another printing calls `onCardChange`, if there is one. It has to replace the original
    /// card with that printing, which the large card then returns to.
    func cardDetail(
        _ tappedCard: Binding<TappedCard?>,
        isSourceHidden: Binding<Bool>,
        variants: CardDetailVariants = .artworks,
        onCardChange: ((ScryfallClient.CardResult) -> Void)? = nil
    ) -> some View {
        modifier(
            CardDetailPresentation(
                tappedCard: tappedCard,
                isSourceHidden: isSourceHidden,
                variants: variants,
                onCardChange: onCardChange
            )
        )
    }
}

private struct CardDetailPresentation: ViewModifier {
    @Binding var tappedCard: TappedCard?
    @Binding var isSourceHidden: Bool
    let variants: CardDetailVariants
    let onCardChange: ((ScryfallClient.CardResult) -> Void)?

    func body(content: Content) -> some View {
        content
            // Unlike an overlay, a clear cover also sits above the tab bar.
            .fullScreenCover(item: $tappedCard) { tappedCard in
                detail(for: tappedCard)
                    .presentationBackground(.clear)
            }
    }

    private func detail(for tappedCard: TappedCard) -> some View {
        CardDetailView(
            card: tappedCard.card,
            variants: variants,
            sourceFrame: GradedCardMetrics.cardFrame(in: tappedCard.frame),
            image: tappedCard.image,
            isSourceHidden: $isSourceHidden,
            onCardChange: onCardChange,
            onClose: {
                withTransaction(\.disablesAnimations, true) {
                    self.tappedCard = nil
                }
            }
        )
    }
}
