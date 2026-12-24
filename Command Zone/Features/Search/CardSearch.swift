import Foundation
import Observation

/// Finds cards by name as the user types.
@Observable
final class CardSearch {
    struct Query: Hashable {
        let name: String
        /// The colors to include, or `nil` for every card.
        let colors: Set<ManaColor>?

        init(text: String, colors: Set<ManaColor>? = nil) {
            name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.colors = colors
        }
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
    /// The printings to show in place of the results, by oracle ID. Starts over with each new search.
    private(set) var variants: [UUID: ScryfallClient.CardResult] = [:]
    /// The latest search asked for, which `phase` may not have caught up with yet.
    @ObservationIgnored private var query: Query?
    /// The card that the search started with.
    @ObservationIgnored private let initialCard: ScryfallClient.CardResult?
    @ObservationIgnored private let initialQuery: Query?

    init() {
        initialCard = nil
        initialQuery = nil
    }

    /// Starts with a card as the only result. A search for its name then shows it first, in place of
    /// its other printings.
    init(startingWith card: ScryfallClient.CardResult) {
        let query = Query(text: card.printedName)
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

    /// Waits for a pause in typing or filter changes, unless this is the first search. Cancel the previous
    /// call before each new one.
    func searchAfterPause(for query: Query) async {
        let isFirstSearch = self.query == nil
        self.query = query
        guard !query.name.isEmpty else {
            phase = .idle
            return
        }
        // The results may reappear without the search having changed.
        if case .loaded(let results) = phase, results.query == query, !results.isPreview { return }
        if !isFirstSearch {
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }
        }
        await search()
    }

    /// Shows a printing in place of the result for the same card.
    func showVariant(_ variant: ScryfallClient.CardResult) {
        guard let oracleID = variant.oracleID else { return }
        variants[oracleID] = variant
    }

    /// The printing that's shown for a result, which is the result itself unless it was replaced.
    func shownVariant(of card: ScryfallClient.CardResult) -> ScryfallClient.CardResult {
        card.oracleID.flatMap { variants[$0] } ?? card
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
            let page = try await ScryfallClient.searchCards(named: query.name, colors: query.colors)
            newPhase = .loaded(Results(query: query, firstPage: withInitialCard(page, for: query)))
        } catch {
            newPhase = .failed
        }

        // Ignore a response if the search has changed since.
        guard !Task.isCancelled, query == self.query else { return }
        if case .loaded(let results) = phase, results.query == query {} else {
            variants = [:]
        }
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
