import Foundation
import Observation

/// Finds cards by name as the user types, and by filters.
@Observable
final class CardSearch {
    struct Query: Hashable {
        let name: String
        /// The colors to include, or `nil` for every card.
        let colors: Set<ManaColor>?
        let filters: CardFilters
        let sorting: CardSorting
        /// Whether to look for every card while there's nothing else to look for.
        let includesAllByDefault: Bool

        init(
            text: String,
            colors: Set<ManaColor>? = nil,
            filters: CardFilters = CardFilters(),
            sorting: CardSorting = .mostPopular,
            includesAllByDefault: Bool = false
        ) {
            name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.colors = colors
            self.filters = filters
            self.sorting = sorting
            self.includesAllByDefault = includesAllByDefault
        }

        /// Whether it doesn't look for anything yet.
        var isEmpty: Bool { name.isEmpty && filters.terms.isEmpty && !includesAllByDefault }
    }

    struct Results {
        /// The search these results are for.
        let query: Query
        let firstPage: ScryfallClient.CardPage
        /// Whether these only stand in until the search finishes.
        var isPreview = false
    }

    enum Phase {
        case idle
        case loading
        case loaded(Results)
        case failed
    }

    private(set) var phase = Phase.idle
    /// The latest search asked for, which `phase` may not have caught up with yet.
    @ObservationIgnored private var query: Query?
    /// The card that the search started with.
    @ObservationIgnored private let initialCard: ScryfallClient.CardResult?
    @ObservationIgnored private let initialQuery: Query?

    init() {
        initialCard = nil
        initialQuery = nil
    }

    /// Starts with a card as the only result. A search for `name`, which has to be one of its names, then shows it first, in place
    /// of its other printings.
    init(startingWith card: ScryfallClient.CardResult, named name: String) {
        let query = Query(text: name)
        initialCard = card
        initialQuery = query
        phase = .loaded(
            Results(
                query: query,
                firstPage: ScryfallClient.CardPage(data: [card], nextPage: nil),
                isPreview: true
            )
        )
    }

    /// Waits for a pause in typing or color changes, unless this is the first search. Other filters only change once the user
    /// is done with all of them. Cancel the previous call before each new one.
    ///
    /// The search field already waited for a pause before changing the name. This waits for a longer one, because Scryfall
    /// limits how often the app can search.
    func searchAfterPause(for query: Query) async {
        let lastQuery = self.query
        let needsPause = lastQuery.map { $0.name != query.name || $0.colors != query.colors } ?? false
        self.query = query
        guard !query.isEmpty else {
            phase = .idle
            return
        }
        // The results may reappear without the search having changed.
        if case .loaded(let results) = phase, results.query == query, !results.isPreview { return }
        if needsPause {
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
        }
        await search()
    }

    /// Runs the latest search right away.
    func search() async {
        guard let query else { return }
        // Keep showing the previous results while the next ones load.
        if case .loaded(let results) = phase, !results.firstPage.data.isEmpty {} else {
            phase = .loading
        }

        let newPhase: Phase
        do {
            let page = try await ScryfallClient.searchCards(
                named: query.name,
                colors: query.colors,
                filters: query.filters,
                sorting: query.sorting
            )
            newPhase = .loaded(Results(query: query, firstPage: withInitialCard(page, for: query)))
        } catch {
            newPhase = .failed
        }

        // Ignore a response if the search has changed since.
        guard !Task.isCancelled, query == self.query else { return }
        phase = newPhase
    }

    private func withInitialCard(
        _ page: ScryfallClient.CardPage,
        for query: Query
    ) -> ScryfallClient.CardPage {
        guard let initialCard, query == initialQuery else { return page }
        let otherCards = page.data.filter { card in
            card.id != initialCard.id
                && (card.oracleID == nil || card.oracleID != initialCard.oracleID)
        }
        return ScryfallClient.CardPage(data: [initialCard] + otherCards, nextPage: page.nextPage)
    }
}
