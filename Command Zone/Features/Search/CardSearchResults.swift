import SwiftUI

/// A grid of the cards that match a search, which runs whenever `query` changes.
struct CardSearchResults: View {
    let search: CardSearch
    let query: CardSearch.Query
    /// The card to leave a gap for while it's shown elsewhere.
    var hiddenCardID: UUID?
    /// The card that's shown large elsewhere, which leaves its case empty.
    var enlargedCardID: UUID?
    /// Called with a card, its frame in global coordinates, and its image if that has loaded.
    let onSelect: (ScryfallClient.CardResult, CGRect, Image?) -> Void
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
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                variants: search.variants,
                hiddenCardID: hiddenCardID,
                enlargedCardID: enlargedCardID,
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

/// Says that cards couldn't be loaded, with a button to try again.
struct LoadFailedView: View {
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn’t Load Cards", systemImage: "wifi.exclamationmark")
        } description: {
            Text("Check your connection and try again.")
        } actions: {
            Button("Try Again") {
                Task { await retry() }
            }
        }
    }
}
