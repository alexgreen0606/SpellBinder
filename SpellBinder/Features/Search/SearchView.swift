import SwiftData
import SwiftUI

struct SearchView: View {
    /// The color filter is hidden for now. While it is, searches include cards of every color and
    /// colorless cards.
    private static let isColorFilterEnabled = false

    @Environment(CollectionNavigator.self) private var navigator
    @State private var category = SearchCategory.cards
    @State private var searchText = ""
    @State private var selectedColors = Set(ManaColor.allCases)
    @State private var search = CardSearch()
    @State private var cardPresenter = CardPresenter()
    /// The results that the large card is in. They stay the same if the search changes behind it.
    @State private var openPages: CardPages?
    @FocusState private var isSearchFocused: Bool

    private var query: CardSearch.Query {
        CardSearch.Query(
            text: searchText,
            colors: Self.isColorFilterEnabled ? selectedColors : nil
        )
    }

    var body: some View {
        NavigationStack {
            content
                .searchable(text: $searchText, prompt: category.searchPrompt)
                .searchFocused($isSearchFocused)
                // Keeps the toolbar visible while searching.
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .autocorrectionDisabled()
                // Without this, an empty large title leaves a gap above the content.
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        categoryPicker
                    }
                    if Self.isColorFilterEnabled {
                        ToolbarItem(placement: .topBarLeading) {
                            ColorFilterBar(selection: $selectedColors)
                        }
                    }
                }
        }
        // Captures the pages, because the large card would only see the first ones otherwise.
        .cardCarousel(cardPresenter, actions: CardCarouselActions(onAdd: add)) { [openPages] in
            (openPages?.cards ?? []).enumerated().map { index, card in
                var item = CardCarouselItem(card)
                item.column = index % CardGrid.columns.count
                return item
            }
        } onShow: { [openPages] cardID in
            // Loads more results before the user swipes to the last one.
            if let openPages, openPages.cards.suffix(10).contains(where: { $0.id == cardID }) {
                Task { await openPages.loadMore() }
            }
        } footer: { [openPages] in
            if let openPages, openPages.didFailToLoadMore {
                VStack(spacing: 12) {
                    Text("Couldn’t load more cards.")
                    Button("Try Again") {
                        Task { await openPages.loadMore() }
                    }
                }
                .padding()
                .foregroundStyle(.white)
            }
        }
    }

    /// Opens the sheet for adding a card in place of the large one.
    private func add(_ expandedCard: ExpandedCard, flight: CardFlight) {
        guard let card = openPages?.cards.first(where: { $0.id == expandedCard.item.id }) else { return }
        navigator.sheet = .card(
            destination: nil,
            card: TappedCard(card: card, frame: .zero, image: expandedCard.image),
            flight: flight
        )
    }

    private var categoryPicker: some View {
        Picker("Search for", selection: $category) {
            ForEach(SearchCategory.allCases, id: \.self) { category in
                Text(category.title)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        // Gives each segment more room than its text needs.
        .frame(minWidth: 240)
    }

    @ViewBuilder
    private var content: some View {
        switch category {
        case .cards:
            CardSearchResults(
                search: search,
                query: query
            ) { tappedCard, pages in
                isSearchFocused = false
                openPages = pages
                cardPresenter.open(tappedCard.id, image: tappedCard.image)
            }
            // Keeps the first row away from the picker above it.
            .contentMargins(.top, 12, for: .scrollContent)
        case .sets:
            ContentUnavailableView("Set Search Coming Soon", systemImage: "rectangle.stack")
        case .decks:
            ContentUnavailableView("Deck Search Coming Soon", systemImage: "square.stack")
        }
    }
}

#Preview {
    SearchView()
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
