import SwiftUI

/// A tappable card in a grid that reports where it is on screen, so it can be animated from there.
struct CardGridItem: View {
    let card: ScryfallClient.CardResult
    /// Which finish to show, or `nil` for the card's default one.
    var finish: CardFinish?
    /// Which language to show, or `nil` for the card's own.
    var language: CardLanguage?
    /// Shown until the image of the card's front loads.
    var placeholder: Image?
    /// Called with the frame of the card's case in global coordinates, and the image of its front if that has
    /// loaded.
    let onSelect: (CGRect, Image?) -> Void
    /// Called with the case's new frame in global coordinates whenever it moves.
    let onMove: (CGRect) -> Void
    /// Called with the image of the card's front once it loads.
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
                    language: language
                )
            ) {
                CardSidesView(
                    name: card.printedName,
                    url: card.images?.normal,
                    back: card.back,
                    placeholder: placeholder,
                    onLoad: { newImage in
                        image = newImage
                        onLoad(newImage)
                    }
                )
            }
        }
        .buttonStyle(.plain)
        .cardSource(card.id)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            frame = newFrame
            onMove(newFrame)
        }
    }
}
