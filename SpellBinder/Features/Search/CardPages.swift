import Foundation
import Observation

/// A list of cards from Scryfall that loads one page at a time.
@Observable
final class CardPages {
    private(set) var cards: [ScryfallClient.CardResult]
    private(set) var didFailToLoadMore = false
    /// Where to load more cards from, if there are any.
    private var nextPage: URL?
    @ObservationIgnored private var isLoading = false

    var hasMore: Bool { nextPage != nil }

    init(firstPage: ScryfallClient.CardPage) {
        cards = firstPage.data
        nextPage = firstPage.nextPage
    }

    /// Loads the next page, unless there isn't one or it's already loading.
    func loadMore() async {
        guard !isLoading, let url = nextPage else { return }
        isLoading = true
        defer { isLoading = false }

        didFailToLoadMore = false
        do {
            let page = try await ScryfallClient.page(at: url)
            cards += page.data
            nextPage = page.nextPage
        } catch {
            // It only gets canceled when the cards go away.
            didFailToLoadMore = !Task.isCancelled
        }
    }
}
