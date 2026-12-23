import SwiftUI

struct SearchView: View {
    /// The color filter is hidden for now. While it is, searches include cards of every color and
    /// colorless cards.
    private static let isColorFilterEnabled = false

    @State private var category = SearchCategory.cards
    @State private var searchText = ""
    @State private var selectedColors = Set(ManaColor.allCases)
    @State private var search = CardSearch()
    @State private var tappedCard: TappedCard?
    @State private var isTappedCardHidden = false
    @FocusState private var isSearchFocused: Bool

    private var query: CardSearch.Query {
        CardSearch.Query(
            text: searchText,
            colors: Self.isColorFilterEnabled ? selectedColors : nil
        )
    }

    private var colorFilterPlacement: ToolbarItemPlacement {
        #if os(macOS)
        .navigation
        #else
        .topBarLeading
        #endif
    }

    var body: some View {
        NavigationStack {
            content
                #if !os(visionOS)
                // Avoids a hard-edged band behind the glass toolbar, but keeps the status bar readable.
                .scrollEdgeEffectStyle(.soft, for: .top)
                #endif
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
                        ToolbarItem(placement: colorFilterPlacement) {
                            ColorFilterBar(selection: $selectedColors)
                        }
                    }
                }
        }
        .cardDetail($tappedCard, isSourceHidden: $isTappedCardHidden)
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
                query: query,
                hiddenCardID: isTappedCardHidden ? tappedCard?.id : nil
            ) { card, frame, image in
                isSearchFocused = false
                withTransaction(\.disablesAnimations, true) {
                    tappedCard = TappedCard(card: card, frame: frame, image: image)
                }
            } onMove: { card, frame in
                if tappedCard?.id == card.id {
                    tappedCard?.frame = frame
                }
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
}
