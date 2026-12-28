import SwiftData
import SwiftUI

struct SearchView: View {
    /// The color filter is hidden for now. While it is, searches include cards of every color and
    /// colorless cards.
    private static let isColorFilterEnabled = false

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
        .cardCarousel(cardPresenter) { [openPages] in
            (openPages?.cards ?? []).map { CardCarouselItem($0) }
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
}
