import SwiftUI

/// A scrolling grid of cards that loads more as it nears the end.
///
/// Fades in any cards that are added to the first page. Give it a new identity to show different cards.
struct CardGrid: View {
    static let spacing: CGFloat = 8
    static let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: 3)

    let firstPage: ScryfallClient.CardPage
    /// The card to leave a gap for while it's shown elsewhere.
    let hiddenCardID: UUID?
    /// The card that goes on top of the others when they're stacked. The grid starts scrolled to it.
    let stack: TappedCard?
    /// Whether every card is behind the one in `stack`. Animate this to slide them into the grid.
    let isStacked: Bool
    /// Called with a card and the pages that it's in, which can go on to load more.
    let onSelect: (TappedCard, CardPages) -> Void
    /// Called with a card and its new frame in global coordinates whenever it moves.
    let onMove: (ScryfallClient.CardResult, CGRect) -> Void

    @State private var pages: CardPages

    init(
        firstPage: ScryfallClient.CardPage,
        hiddenCardID: UUID? = nil,
        stack: TappedCard? = nil,
        isStacked: Bool = false,
        onSelect: @escaping (TappedCard, CardPages) -> Void,
        onMove: @escaping (ScryfallClient.CardResult, CGRect) -> Void = { _, _ in }
    ) {
        self.firstPage = firstPage
        self.hiddenCardID = hiddenCardID
        self.stack = stack
        self.isStacked = isStacked
        self.onSelect = onSelect
        self.onMove = onMove
        _pages = State(initialValue: CardPages(firstPage: firstPage))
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
                ForEach(pages.cards) { card in
                    CardGridItem(
                        card: card,
                        placeholder: card.id == stack?.card.id ? stack?.image : nil
                    ) { frame, image in
                        onSelect(TappedCard(card: card, frame: frame, image: image), pages)
                    } onMove: { frame in
                        onMove(card, frame)
                    }
                    .opacity(isHidden(card) ? 0 : 1)
                    .visualEffect { [stackFrame = isStacked ? stack?.frame : nil] content, proxy in
                        content.offset(Self.offset(from: proxy.frame(in: .global), to: stackFrame))
                    }
                    .zIndex(card.id == stack?.card.id ? 1 : 0)
                    .onAppear {
                        if card.id == pages.cards.last?.id {
                            Task { await pages.loadMore() }
                        }
                    }
                }
            }
            .padding(.horizontal)
            // Not a footer of the grid, because the grid would include its height when it guesses how tall
            // the rows are. After scrolling quickly, that would keep the last row out of reach.
            if pages.didFailToLoadMore {
                Button("Couldn’t load more. Try again.") {
                    Task { await pages.loadMore() }
                }
                .padding()
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: firstPage.data.map(\.id)) {
            withAnimation {
                pages = CardPages(firstPage: firstPage)
            }
        }
    }

    private func isHidden(_ card: ScryfallClient.CardResult) -> Bool {
        // Stacked cards would show through the glass of the one on top.
        card.id == hiddenCardID || (isStacked && card.id != stack?.card.id)
    }

    nonisolated private static func offset(from frame: CGRect, to stackFrame: CGRect?) -> CGSize {
        guard let stackFrame, !stackFrame.isEmpty else { return .zero }
        return CGSize(width: stackFrame.minX - frame.minX, height: stackFrame.minY - frame.minY)
    }
}
