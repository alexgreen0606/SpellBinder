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
    @State private var isScanning = false
    @FocusState private var isSearchFocused: Bool
    @Namespace private var cameraNamespace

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
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Scan Cards", systemImage: "camera", action: openCamera)
                        }
                        .matchedTransitionSource(id: "camera", in: cameraNamespace)
                    }
                }
        }
        .fullScreenCover(isPresented: $isScanning) {
            CardScannerView()
                .navigationTransition(.zoom(sourceID: "camera", in: cameraNamespace))
        }
        .cardDetails(cardPresenter)
    }

    private func openCamera() {
        guard isSearchFocused else {
            isScanning = true
            return
        }
        isSearchFocused = false
        Task {
            // The search field has to start moving down first. Otherwise it would still be in the middle of the screen when
            // the camera closes, and only move then.
            try? await Task.sleep(for: .milliseconds(100))
            isScanning = true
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
            // Keeps the first row away from the picker above it.
            .contentMargins(.top, CardGrid.topMargin, for: .scrollContent)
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
