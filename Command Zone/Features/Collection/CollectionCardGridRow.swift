import SwiftUI

/// Up to three cards of a grid.
///
/// A row of its own, because a list would load every card in a whole grid at once.
struct CollectionCardGridRow: View {
    static let columnCount = CardGrid.columns.count

    let cards: ArraySlice<CollectionCard>

    var body: some View {
        HStack(alignment: .top, spacing: CardGrid.spacing) {
            ForEach(cards) { card in
                CollectionCardGridItem(card: card)
                    .frame(maxWidth: .infinity)
            }
            // Keeps the cards in an incomplete row the same size.
            ForEach(cards.count..<Self.columnCount, id: \.self) { _ in
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: 0)
            }
        }
    }
}

/// A card in the collection's grid. Tapping it shows it large.
private struct CollectionCardGridItem: View {
    let card: CollectionCard

    @Environment(CollectionCardPresenter.self) private var presenter
    @Environment(CardPrices.self) private var prices
    @State private var image: Image?

    var body: some View {
        Button {
            presenter.open(card, image: image)
        } label: {
            GradedCard(
                setCode: card.setCode,
                collectorNumber: card.collectorNumber,
                finish: card.finish,
                price: prices.price(of: card),
                quantity: card.quantity
            ) {
                CardImageView(name: card.printedName, url: card.imageURL) { newImage in
                    image = newImage
                }
                // Leaves the case empty while the card is shown large.
                .collectionCardSource(card, isWholeCard: true)
            }
        }
        // Without this, tapping anywhere in the row would tap every card in it.
        .buttonStyle(.plain)
    }
}
