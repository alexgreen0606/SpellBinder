import SwiftUI

/// A grid of the cards that match a search, which runs whenever `query` changes.
struct CardSearchResults: View {
    let search: CardSearch
    let query: CardSearch.Query
    /// The card to leave a gap for while it's shown elsewhere.
    var hiddenCardID: UUID?
    let onSelect: (TappedCard) -> Void
    /// Called with a card and its new frame in global coordinates whenever it moves.
    var onMove: (ScryfallClient.CardResult, CGRect) -> Void = { _, _ in }

    var body: some View {
        content
            .task(id: query) {
                await search.searchAfterPause(for: query)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch search.phase {
        case .idle:
            ContentUnavailableView("Search for Cards", systemImage: "magnifyingglass")
        case .loading:
            Color.clear
        case .loaded(let results) where results.firstPage.data.isEmpty:
            ContentUnavailableView(
                "No Results for “\(results.query.name)”",
                systemImage: "magnifyingglass",
                description: results.query.colors.map { colors in
                    Text(
                        colors.isEmpty
                            ? "Only colorless cards are shown. Select a color to see others."
                            : "To see colorless cards, deselect every color."
                    )
                }
            )
        case .loaded(let results):
            CardGrid(
                firstPage: results.firstPage,
                hiddenCardID: hiddenCardID,
                // Each result stands for a card in general. Which printing Scryfall picks for that doesn't mean anything.
                showsVariants: false,
                onSelect: onSelect,
                onMove: onMove
            )
            // Starts each new search at the top.
            .id(results.query)
        case .failed:
            LoadFailedView {
                await search.search()
            }
        }
    }
}

/// Says that cards or something else couldn't be loaded, with a button to try again.
struct LoadFailedView: View {
    var title: LocalizedStringKey = "Couldn’t Load Cards"
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "wifi.exclamationmark")
        } description: {
            Text("Check your connection and try again.")
        } actions: {
            Button("Try Again") {
                Task { await retry() }
            }
        }
    }
}
