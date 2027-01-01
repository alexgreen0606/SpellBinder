import SwiftUI

/// A grid of the cards that match a search, which runs whenever `query` changes.
struct CardSearchResults: View {
    private struct GridID: Hashable {
        let query: CardSearch.Query
        let grouping: CardGrouping
    }

    let search: CardSearch
    let query: CardSearch.Query
    var grouping = CardGrouping.ungrouped
    /// The card to leave a gap for while it's shown elsewhere.
    var hiddenCardID: UUID?
    let onSelect: (TappedCard) -> Void
    /// Called with a card whenever it moves. Doesn't include its image.
    var onMove: (TappedCard) -> Void = { _ in }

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
            let name = results.query.name
            ContentUnavailableView(
                name.isEmpty ? "No Results" : "No Results for “\(name)”",
                systemImage: "magnifyingglass",
                description: hint(for: results.query)
            )
        case .loaded(let results):
            CardGrid(
                firstPage: results.firstPage,
                hiddenCardID: hiddenCardID,
                // Each result stands for a card in general. Which printing Scryfall picks for that doesn't mean anything.
                showsVariants: false,
                grouping: grouping,
                sorting: results.query.sorting,
                onSelect: onSelect,
                onMove: onMove
            )
            // Starts at the top for each new search, and when the cards are grouped in another way.
            .id(GridID(query: results.query, grouping: grouping))
        case .failed:
            LoadFailedView {
                await search.search()
            }
        }
    }

    /// What to change to see more, if anything.
    private func hint(for query: CardSearch.Query) -> Text? {
        if !query.filters.terms.isEmpty {
            return Text("Only cards that match your filters are shown. Change them to see others.")
        }
        return query.colors.map { colors in
            Text(
                colors.isEmpty
                    ? "Only colorless cards are shown. Select a color to see others."
                    : "To see colorless cards, deselect every color."
            )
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
