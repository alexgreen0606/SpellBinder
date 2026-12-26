import SwiftData
import SwiftUI

/// The most valuable cards in the whole collection, no matter where they are, in a row that scrolls
/// sideways. Tapping one shows it large. Takes up no space if no card has a price.
struct TreasuresSection: View {
    private static let maxCount = 5

    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]
    /// Its own, because the list below can show the same cards.
    @State private var cardPresenter = CollectionCardPresenter()

    /// By what one copy is worth, highest first. Copies that are kept in different places count as one.
    private var treasures: [CollectionCardStack] {
        let pricedCards = cards.compactMap { card in
            prices.price(of: card).map { (card: card, price: $0) }
        }
        let sortedCards = pricedCards.sorted { first, second in
            if first.price != second.price {
                return first.price > second.price
            }
            // Keeps cards that are worth the same in the same order.
            return first.card.uuid.uuidString < second.card.uuid.uuidString
        }

        var treasures: [CollectionCardStack] = []
        for (card, _) in sortedCards {
            let index = treasures.firstIndex {
                $0.card.printingID == card.printingID && $0.card.finishName == card.finishName
            }
            if let index {
                treasures[index].copies.append(card)
            } else if treasures.count < Self.maxCount {
                treasures.append(CollectionCardStack(card))
            }
        }
        return treasures
    }

    var body: some View {
        let treasures = treasures
        if !treasures.isEmpty {
            Section {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: CardGrid.spacing) {
                        ForEach(treasures) { treasure in
                            CollectionCardGridItem(stack: treasure)
                                // Cuts off the last visible card, to show that there are more.
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    width / 2.4
                                }
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .scrollIndicators(.hidden)
                // Otherwise it would cut off the shadows and badges.
                .scrollClipDisabled()
                .collectionCardDetail(cardPresenter, stacks: treasures)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                Text("Treasures")
                    .padding(.leading, CollectionNodeList.headerInset)
            }
            // The cards scroll all the way to the edges of the screen.
            .listSectionMargins(.horizontal, 0)
        }
    }
}
