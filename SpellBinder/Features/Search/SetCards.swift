import Foundation
import Observation

/// Every card in a set that matches some filters, loaded one page at a time.
@Observable
final class SetCards {
    enum Phase {
        case loading
        case loaded
        /// Loading again continues from there.
        case failed
    }

    private(set) var phase = Phase.loading
    /// One copy of each card in its default finish, by collector number.
    ///
    /// These look like the user's own cards, so that they can be shown, sorted, and grouped in the same ways. But they
    /// aren't in a model context, so they never get saved. Their `uuid` is the printing's ID.
    private(set) var cards: [CollectionCard] = []

    /// By ID.
    @ObservationIgnored private var printings: [UUID: ScryfallClient.CardResult] = [:]
    /// `nil` once there are no more.
    @ObservationIgnored private var nextPage: URL?

    init(_ set: ScryfallClient.CardSet, filters: CardFilters = CardFilters()) {
        nextPage = ScryfallClient.cardsURL(of: set, filters: filters)
    }

    /// The printing that a card is a copy of.
    func printing(withID id: UUID) -> ScryfallClient.CardResult? { printings[id] }

    /// Loads all the cards that haven't been loaded yet, and remembers their prices.
    func load(updating prices: CardPrices) async {
        if case .loaded = phase { return }
        phase = .loading
        do {
            while let url = nextPage {
                let page = try await ScryfallClient.page(at: url)
                try Task.checkCancellation()
                prices.update(from: page.data)
                add(page.data)
                nextPage = page.nextPage
                if nextPage != nil {
                    // Scryfall limits how often it can be asked.
                    try await Task.sleep(for: .milliseconds(500))
                }
            }
            phase = .loaded
        } catch let error as ScryfallClient.ResponseError where error.statusCode == 400 {
            // The user can type anything into some filters. Nothing matches if Scryfall doesn't understand any of it.
            phase = .loaded
        } catch {
            // It only gets canceled when the page goes away. It continues once that's back.
            if !Task.isCancelled {
                phase = .failed
            }
        }
    }

    private func add(_ results: [ScryfallClient.CardResult]) {
        var newCards: [CollectionCard] = []
        for result in results where printings[result.id] == nil {
            printings[result.id] = result
            let card = CollectionCard(
                card: result,
                finish: result.defaultFinish,
                language: result.language,
                quantity: 1
            )
            card.uuid = result.id
            newCards.append(card)
        }
        cards += newCards
    }
}
