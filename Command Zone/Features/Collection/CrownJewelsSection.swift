import SwiftData
import SwiftUI

/// The most valuable cards in the whole collection, no matter where they are, in a row that scrolls
/// sideways. Takes up no space if no card has a price.
///
/// Tapping one shows it large, so the list needs a `CrownJewelsCarousel` with the same presenter.
struct CrownJewelsSection: View {
    /// Its own, because the list below can show the same cards.
    let presenter: CardPresenter

    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]

    var body: some View {
        let crownJewels = CollectionCardStack.crownJewels(among: cards, prices: prices)
        if !crownJewels.isEmpty {
            Section {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: CardGrid.spacing) {
                        ForEach(crownJewels) { crownJewel in
                            CollectionCardGridItem(stack: crownJewel)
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
                .environment(presenter)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                Text("Favorites")
                    .padding(.leading, CollectionNodeList.headerInset)
            }
            // The cards scroll all the way to the edges of the screen.
            .listSectionMargins(.horizontal, 0)
        }
    }
}

/// Shows the cards of a `CrownJewelsSection` large. Takes up no space.
///
/// Goes outside of the list, because a list can replace the row that something is presented from.
struct CrownJewelsCarousel: View {
    let presenter: CardPresenter

    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]

    var body: some View {
        Color.clear
            .cardCarousel(presenter) {
                CollectionCardStack.crownJewels(among: cards, prices: prices)
                    .map { $0.carouselItem(with: prices) }
            }
    }
}

private extension CollectionCardStack {
    /// The cards that are worth the most, by what one copy is worth, highest first. Copies that are kept in
    /// different places count as one.
    static func crownJewels(among cards: [CollectionCard], prices: CardPrices) -> [CollectionCardStack] {
        let maxCount = 5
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

        var crownJewels: [CollectionCardStack] = []
        for (card, _) in sortedCards {
            let index = crownJewels.firstIndex {
                $0.card.printingID == card.printingID && $0.card.finishName == card.finishName
            }
            if let index {
                crownJewels[index].copies.append(card)
            } else if crownJewels.count < maxCount {
                crownJewels.append(CollectionCardStack(card))
            }
        }
        return crownJewels
    }
}
