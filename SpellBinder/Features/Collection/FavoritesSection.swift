import SwiftData
import SwiftUI

/// Cards that a `FavoritesSection` still has even if they aren't favorites. A card that's unfavorited while it's large is
/// one of them until it closes, so that it can zoom back into its place and be favorited again.
///
/// Not a view's state, because the large card would update before it had the new one, and close.
@Observable
final class KeptFavorites {
    fileprivate(set) var cardIDs: Set<UUID> = []
}

/// The user's favorites from a whole library, no matter where they are, in a row that scrolls sideways. The ones in the
/// lists are called grails.
///
/// The most valuable ones go first. Takes up no space if there are none.
///
/// Tapping one shows it large, so the list needs a `LargeFavoriteCard` with the same presenter.
struct FavoritesSection: View {
    let library: CardLibrary
    /// Its own, because the list below can show the same cards.
    let presenter: CardPresenter
    let keptFavorites: KeptFavorites

    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]

    init(library: CardLibrary, presenter: CardPresenter, keptFavorites: KeptFavorites) {
        self.library = library
        self.presenter = presenter
        self.keptFavorites = keptFavorites
        _cards = Query(filter: CollectionCard.isAnywhere(in: library))
    }

    var body: some View {
        let favorites = CollectionCardStack.favorites(among: cards, keeping: keptFavorites.cardIDs, prices: prices)
        if !favorites.isEmpty {
            Section {
                ScrollView(.horizontal) {
                    // Lazy, because there's no limit to how many favorites there are.
                    LazyHStack(alignment: .top, spacing: CardGrid.spacing) {
                        ForEach(favorites) { favorite in
                            FavoriteCard(stack: favorite)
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
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(library.favoritesName))
                .environment(presenter)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                // The image is part of the text, because VoiceOver would read it separately otherwise.
                Text("\(library.favoritesImage) \(Text(library.favoritesName))")
                    .accessibilityLabel(Text(library.favoritesName))
                    // Lines up with the first card.
                    .padding(.leading)
                    .listRowInsets(.leading, 0)
            }
            // The cards scroll all the way to the edges of the screen.
            .listSectionMargins(.horizontal, 0)
        }
    }
}

/// A card of a `FavoritesSection`. Makes sure that it notices when it appears.
///
/// A list makes a new row right away, even if it isn't on screen, like when the first favorite is added further down. The
/// controller in the card's `ContextMenuContainer` appears at that point, and its content never finds out when the row
/// really does. Then the card has no image, and nothing can zoom or fly to it, until it's made again.
private struct FavoriteCard: View {
    let stack: CollectionCardStack

    @Environment(CardPresenter.self) private var presenter
    @State private var isRemade = false

    var body: some View {
        Group {
            // Changing the branch makes the card again. With an `id` instead, the row would stop updating when the favorites
            // change.
            if isRemade {
                card
            } else {
                card
            }
        }
        .task {
            // The card only says where it is once it has appeared.
            let hasAppeared = await presenter.waitForSource(of: stack.id)
            if !hasAppeared, !Task.isCancelled {
                isRemade.toggle()
            }
        }
    }

    private var card: some View {
        CollectionCardGridItem(stack: stack, isAmongFavorites: true)
    }
}

/// Shows a card of a `FavoritesSection` large, with a button to unfavorite it. Takes up no space.
///
/// Goes outside of the list, because a list can replace the row that something is presented from.
struct LargeFavoriteCard: View {
    /// The same as the section's.
    let library: CardLibrary
    let presenter: CardPresenter
    /// The same as the section's.
    let keptFavorites: KeptFavorites

    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]

    init(library: CardLibrary, presenter: CardPresenter, keptFavorites: KeptFavorites) {
        self.library = library
        self.presenter = presenter
        self.keptFavorites = keptFavorites
        _cards = Query(filter: CollectionCard.isAnywhere(in: library))
    }

    var body: some View {
        Color.clear
            .largeCard(presenter, actions: LargeCardActions(library: library, isFavorite: isFavorite)) { cardID in
                favorite(with: cardID)?.largeCardItem(with: prices)
            }
            .onChange(of: presenter.presentation == nil) { _, isClosed in
                guard isClosed else { return }
                withAnimation {
                    keptFavorites.cardIDs = []
                }
            }
    }

    private func favorite(with id: UUID) -> CollectionCardStack? {
        CollectionCardStack.favorites(among: cards, keeping: keptFavorites.cardIDs, prices: prices)
            .first { $0.id == id }
    }

    private func isFavorite(_ cardID: UUID) -> Binding<Bool> {
        Binding {
            favorite(with: cardID)?.isFavorite ?? false
        } set: { isFavorite in
            guard let stack = favorite(with: cardID) else { return }
            keptFavorites.cardIDs = Set(stack.copies.map(\.uuid))
            stack.setFavorite(isFavorite, in: modelContext)
        }
    }
}

private extension CollectionCardStack {
    /// The favorites and the cards with `keptIDs`, by what one copy is worth, highest first. Ones without a price go
    /// last. Copies that are kept in different places count as one.
    static func favorites(
        among cards: [CollectionCard],
        keeping keptIDs: Set<UUID>,
        prices: CardPrices
    ) -> [CollectionCardStack] {
        let favorites = cards
            .filter { $0.isFavorite || keptIDs.contains($0.uuid) }
            .map { (card: $0, price: prices.price(of: $0)) }
        let sortedFavorites = favorites.sorted { first, second in
            switch (first.price, second.price) {
            case (let firstPrice?, let secondPrice?) where firstPrice != secondPrice: firstPrice > secondPrice
            case (_?, nil): true
            case (nil, _?): false
            // Keeps cards that are worth the same in the same order.
            default: first.card.uuid.uuidString < second.card.uuid.uuidString
            }
        }

        struct Printing: Hashable {
            let id: UUID
            let finishName: String
        }
        var stacks: [CollectionCardStack] = []
        var indices: [Printing: Int] = [:]
        for (card, _) in sortedFavorites {
            // Without an ID, there's no telling whether two cards are the same.
            let printing = card.printingID.map { Printing(id: $0, finishName: card.finishName) }
            if let printing, let index = indices[printing] {
                stacks[index].copies.append(card)
            } else {
                if let printing {
                    indices[printing] = stacks.count
                }
                stacks.append(CollectionCardStack(card))
            }
        }
        return stacks
    }
}
