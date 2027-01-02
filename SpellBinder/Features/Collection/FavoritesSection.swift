import SwiftData
import SwiftUI

/// Cards that a `FavoritesSection` still has even if they aren't favorites. The ones that are unfavorited while a card is large
/// are among them until that closes, so that they can zoom back into their place and be favorited again.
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
    /// Only shows the favorites that match these.
    let filters: CardFilters

    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]

    init(library: CardLibrary, presenter: CardPresenter, keptFavorites: KeptFavorites, filters: CardFilters) {
        self.library = library
        self.presenter = presenter
        self.keptFavorites = keptFavorites
        self.filters = filters
        _cards = Query(filter: CollectionCard.isAnywhere(in: library))
    }

    var body: some View {
        let matcher = CardFilterMatcher(filters)
        let favorites = CollectionCardStack.favorites(among: cards, keeping: keptFavorites.cardIDs, prices: prices)
            .filter { matcher.matches(prices.filterable($0.card)) }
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
                Text(library.favoritesName)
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

/// Shows a card of a `FavoritesSection` large, with a button to unfavorite it and the others to swipe to. Takes up no space.
///
/// Goes outside of the list, because a list can replace the row that something is presented from.
struct LargeFavoriteCard: View {
    /// The same as the section's.
    let library: CardLibrary
    let presenter: CardPresenter
    /// The same as the section's.
    let keptFavorites: KeptFavorites
    /// The same as the section's.
    let filters: CardFilters

    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Query private var cards: [CollectionCard]

    init(library: CardLibrary, presenter: CardPresenter, keptFavorites: KeptFavorites, filters: CardFilters) {
        self.library = library
        self.presenter = presenter
        self.keptFavorites = keptFavorites
        self.filters = filters
        _cards = Query(filter: CollectionCard.isAnywhere(in: library))
    }

    var body: some View {
        Color.clear
            .largeCard(presenter, actions: LargeCardActions(library: library, setFavorite: setFavorite)) {
                pages
            }
            .onChange(of: presenter.presentation == nil) { _, isClosed in
                guard isClosed else { return }
                withAnimation {
                    keptFavorites.cardIDs = []
                }
            }
    }

    private var pages: LargeCardPages {
        let matcher = CardFilterMatcher(filters)
        let favorites = CollectionCardStack.favorites(among: cards, keeping: keptFavorites.cardIDs, prices: prices)
            .filter { matcher.matches(prices.filterable($0.card)) }
        let favoritesByID = Dictionary(favorites.map { ($0.id, $0) }) { first, _ in first }
        return LargeCardPages(
            pages: favorites.map { LargeCardPages.Page(id: $0.id) },
            isFavorite: { favoritesByID[$0]?.isFavorite ?? false }
        ) { cardID in
            favoritesByID[cardID]?.largeCardItem(with: prices)
        }
    }

    private func favorite(with id: UUID) -> CollectionCardStack? {
        CollectionCardStack.favorites(among: cards, keeping: keptFavorites.cardIDs, prices: prices)
            .first { $0.id == id }
    }

    private func setFavorite(_ cardID: UUID, _ isFavorite: Bool) {
        guard let stack = favorite(with: cardID) else { return }
        keptFavorites.cardIDs.formUnion(stack.copies.map(\.uuid))
        stack.setFavorite(isFavorite, in: modelContext)
    }
}

private extension CollectionCardStack {
    /// The favorites and the cards with `keptIDs`, by what one copy is worth, highest first. Ones without a price go
    /// last. Copies of the same card in the same finish and language count as one, no matter where they're kept.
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

        var stacks: [CollectionCardStack] = []
        var indices: [CollectionCard.CopyID: Int] = [:]
        for (card, _) in sortedFavorites {
            // Without an ID, there's no telling whether two cards are the same.
            let copyID = card.copyID
            if let copyID, let index = indices[copyID] {
                stacks[index].copies.append(card)
            } else {
                if let copyID {
                    indices[copyID] = stacks.count
                }
                stacks.append(CollectionCardStack(card))
            }
        }
        return stacks
    }
}
