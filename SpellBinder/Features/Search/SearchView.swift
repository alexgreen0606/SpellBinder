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
    @State private var setSearch = SetSearch()
    @State private var cardPresenter = CardPresenter()
    @State private var filters = CardFilters()
    @AppStorage("cardSorting.search") private var sorting = CardSorting.mostPopular
    @State private var isFiltering = false
    @State private var isScanning = false
    @FocusState private var isSearchFocused: Bool
    @Namespace private var toolbarNamespace

    private var query: CardSearch.Query {
        CardSearch.Query(
            text: searchText,
            colors: Self.isColorFilterEnabled ? selectedColors : nil,
            filters: filters,
            sorting: sorting,
            includesAllByDefault: true
        )
    }

    var body: some View {
        NavigationStack {
            content
                .debouncedSearchable(text: $searchText, prompt: category.searchPrompt)
                .searchFocused($isSearchFocused)
                // Keeps the toolbar visible while searching.
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .autocorrectionDisabled()
                // Without this, an empty large title leaves a gap above the content.
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: ScryfallClient.CardSet.self) { set in
                    SetPage(set: set)
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        categoryPicker
                    }
                    if Self.isColorFilterEnabled {
                        ToolbarItem(placement: .topBarLeading) {
                            ColorFilterBar(selection: $selectedColors)
                        }
                    }
                    if category == .cards {
                        ToolbarItem(placement: .topBarLeading) {
                            filterButton
                        }
                        .matchedTransitionSource(id: "filter", in: toolbarNamespace)
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Scan Cards", systemImage: "camera.viewfinder") {
                                afterClosingKeyboard { isScanning = true }
                            }
                        }
                        .matchedTransitionSource(id: "camera", in: toolbarNamespace)
                    }
                }
        }
        .fullScreenCover(isPresented: $isScanning) {
            CardScannerView()
                .navigationTransition(.zoom(sourceID: "camera", in: toolbarNamespace))
        }
        .cardFilterSheet(
            isPresented: $isFiltering,
            filters: $filters,
            zoomingFrom: "filter",
            in: toolbarNamespace
        )
        .cardDetails(cardPresenter)
    }

    private var filterButton: some View {
        Button("Filter", systemImage: "line.3.horizontal.decrease") {
            afterClosingKeyboard { isFiltering = true }
        }
        .badge(filters.activeCount)
        .accessibilityValue("\(filters.activeCount) Active")
    }

    /// Closes the keyboard if it's open, then does something that covers the page, like opening a sheet.
    private func afterClosingKeyboard(_ action: @escaping () -> Void) {
        guard isSearchFocused else {
            action()
            return
        }
        isSearchFocused = false
        Task {
            // The search field has to start moving down first. Otherwise it would still be in the middle of the screen when
            // the page is back, and only move then.
            try? await Task.sleep(for: .milliseconds(100))
            action()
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
            ) { tappedCard in
                isSearchFocused = false
                cardPresenter.openDetails(
                    of: LargeCardItem(tappedCard.card),
                    image: tappedCard.image,
                    label: nil
                )
            }
            .fixedHeader {
                CardSortChip(sorting: $sorting) { isSearchFocused = false }
            }
        case .sets:
            SetSearchResults(search: setSearch, text: searchText)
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
