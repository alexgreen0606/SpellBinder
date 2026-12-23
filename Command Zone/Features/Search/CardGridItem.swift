import SwiftUI

/// A tappable card in a grid that reports where it is on screen, so it can be zoomed from there.
struct CardGridItem: View {
    let card: ScryfallClient.CardResult
    /// Shown until the card's own image loads.
    var placeholder: Image?
    /// Called with the card's frame in global coordinates, and its image if that has loaded.
    let onSelect: (CGRect, Image?) -> Void
    /// Called with the card's new frame in global coordinates whenever it moves.
    let onMove: (CGRect) -> Void
    /// Called with the card's image once it loads.
    var onLoad: (Image) -> Void = { _ in }

    @State private var frame = CGRect.zero
    @State private var image: Image?

    var body: some View {
        Button {
            onSelect(frame, image)
        } label: {
            CardImageView(
                name: card.printedName,
                url: card.faces.first?.images.normal,
                placeholder: placeholder,
                onLoad: { newImage in
                    image = newImage
                    onLoad(newImage)
                }
            )
            // Hides cards behind this one while its image loads.
            .background(.background, in: CardShape())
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
