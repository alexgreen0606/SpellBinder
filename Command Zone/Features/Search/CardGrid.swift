import SwiftUI

/// A scrolling grid of cards that loads more as it nears the end.
///
/// Fades in any cards that are added to the first page. Give it a new identity to show different cards.
struct CardGrid: View {
    static let spacing: CGFloat = 8
    static let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: 3)

    let firstPage: ScryfallClient.CardPage
    /// The printings to show in place of cards, by oracle ID.
    let variants: [UUID: ScryfallClient.CardResult]
    /// The card to leave a gap for while it's shown elsewhere.
    let hiddenCardID: UUID?
    /// The card that's shown large elsewhere, which leaves a gap for it.
    let enlargedCardID: UUID?
    /// The card that goes on top of the others when they're stacked. The grid starts scrolled to it.
    let stack: TappedCard?
    /// Whether every card is behind the one in `stack`. Animate this to slide them into the grid.
    let isStacked: Bool
    /// Called with a card, its frame in global coordinates, and its image if that has loaded.
    let onSelect: (ScryfallClient.CardResult, CGRect, Image?) -> Void
    /// Called with a card and its new frame in global coordinates whenever it moves.
    let onMove: (ScryfallClient.CardResult, CGRect) -> Void

    @State private var cards: [ScryfallClient.CardResult]
    /// Where to load more cards from, if there are any.
    @State private var nextPage: URL?
    /// The page to load now, or the last one that was.
    @State private var requestedPage: URL?
    @State private var didFailToLoadMore = false

    init(
        firstPage: ScryfallClient.CardPage,
        variants: [UUID: ScryfallClient.CardResult] = [:],
        hiddenCardID: UUID? = nil,
        enlargedCardID: UUID? = nil,
        stack: TappedCard? = nil,
        isStacked: Bool = false,
        onSelect: @escaping (ScryfallClient.CardResult, CGRect, Image?) -> Void,
        onMove: @escaping (ScryfallClient.CardResult, CGRect) -> Void = { _, _ in }
    ) {
        self.firstPage = firstPage
        self.variants = variants
        self.hiddenCardID = hiddenCardID
        self.enlargedCardID = enlargedCardID
        self.stack = stack
        self.isStacked = isStacked
        self.onSelect = onSelect
        self.onMove = onMove
        _cards = State(initialValue: firstPage.data)
        _nextPage = State(initialValue: firstPage.nextPage)
    }

    var body: some View {
        ScrollViewReader { reader in
            grid
                .onAppear {
                    if let stack {
                        reader.scrollTo(stack.card.id, anchor: UnitPoint(x: 0.5, y: 0.25))
                    }
                }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: Self.spacing) {
                ForEach(cards) { result in
                    let card = result.oracleID.flatMap { variants[$0] } ?? result
                    CardGridItem(
                        card: card,
                        isEnlarged: card.id == enlargedCardID,
                        placeholder: card.id == stack?.card.id ? stack?.image : nil
                    ) { frame, image in
                        onSelect(card, frame, image)
                    } onMove: { frame in
                        onMove(card, frame)
                    }
                    // Forgets the previous card's image.
                    .id(card.id)
                    .opacity(isHidden(card) ? 0 : 1)
                    .visualEffect { [stackFrame = isStacked ? stack?.frame : nil] content, proxy in
                        content.offset(Self.offset(from: proxy.frame(in: .global), to: stackFrame))
                    }
                    .zIndex(card.id == stack?.card.id ? 1 : 0)
                    .onAppear {
                        if result.id == cards.last?.id {
                            requestedPage = nextPage
                        }
                    }
                }
            }
            .padding(.horizontal)
            // Not a footer of the grid, because the grid would include its height when it guesses how tall
            // the rows are. After scrolling quickly, that would keep the last row out of reach.
            if didFailToLoadMore {
                Button("Couldn’t load more. Try again.") {
                    Task { await loadMore() }
                }
                .padding()
            }
        }
        .task(id: requestedPage) {
            await loadMore()
        }
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: firstPage.data.map(\.id)) {
            withAnimation {
                cards = firstPage.data
                nextPage = firstPage.nextPage
                requestedPage = nil
                didFailToLoadMore = false
            }
        }
    }

    private func isHidden(_ card: ScryfallClient.CardResult) -> Bool {
        // Stacked cards would show through the glass of the one on top.
        card.id == hiddenCardID || (isStacked && card.id != stack?.card.id)
    }

    nonisolated private static func offset(from frame: CGRect, to stackFrame: CGRect?) -> CGSize {
        guard let stackFrame else { return .zero }
        return CGSize(width: stackFrame.minX - frame.minX, height: stackFrame.minY - frame.minY)
    }

    /// Loads the requested page, unless it already has been.
    private func loadMore() async {
        guard let url = requestedPage, url == nextPage else { return }
        didFailToLoadMore = false
        do {
            let page = try await ScryfallClient.page(at: url)
            // The cards may have been replaced while this was loading.
            guard url == nextPage else { return }
            cards += page.data
            nextPage = page.nextPage
        } catch {
            guard !Task.isCancelled else { return }
            didFailToLoadMore = true
        }
    }
}
