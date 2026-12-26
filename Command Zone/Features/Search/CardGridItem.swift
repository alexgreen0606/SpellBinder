import SwiftUI

/// A tappable card in a grid that reports where it is on screen, so it can be animated from there.
struct CardGridItem: View {
    let card: ScryfallClient.CardResult
    /// Which finish to show, or `nil` for the card's default one.
    var finish: CardFinish?
    /// Which language to show, or `nil` for the card's own.
    var language: CardLanguage?
    var quantity = 1
    /// Leaves its space empty while the card is shown large.
    var isEnlarged = false
    /// Shown until the card's own image loads.
    var placeholder: Image?
    /// Called with the frame of the card's case in global coordinates, and its image if that has loaded.
    let onSelect: (CGRect, Image?) -> Void
    /// Called with the case's new frame in global coordinates whenever it moves.
    let onMove: (CGRect) -> Void
    /// Called with the card's image once it loads.
    var onLoad: (Image) -> Void = { _ in }

    @State private var frame = CGRect.zero
    @State private var image: Image?

    var body: some View {
        Button {
            onSelect(frame, image)
        } label: {
            GradedCard(
                details: GradedCardDetails(
                    of: card,
                    finish: finish,
                    language: language,
                    quantity: quantity
                )
            ) {
                CardImageView(
                    name: card.printedName,
                    url: card.faces.first?.images.normal,
                    placeholder: placeholder,
                    onLoad: { newImage in
                        image = newImage
                        onLoad(newImage)
                    }
                )
            }
            .opacity(isEnlarged ? 0 : 1)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            frame = newFrame
            onMove(newFrame)
        }
    }
}
