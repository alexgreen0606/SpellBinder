import SwiftUI

/// A scrolling grid of cards that loads more as it nears the end.
///
/// If the cards are grouped, any page can have cards for any group. Then it loads many at once instead, and has a button to
/// load more.
///
/// Fades in any cards that are added to the first page. Give it a new identity to show different cards.
struct CardGrid: View {
    static let spacing: CGFloat = 8
    /// The space between a toolbar and the content that starts below it.
    static let topMargin: CGFloat = 12
    /// How many cards to load at once if they're grouped.
    private static let groupedCardCount = 2000
    static let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: 3)

    let firstPage: ScryfallClient.CardPage
    /// The card to leave a gap for while it's shown elsewhere.
    let hiddenCardID: UUID?
    /// Whether to leave a gap for other cards too.
    let isHiddenElsewhere: (UUID) -> Bool
    /// Goes below the cards, if something else loads the rest.
    let moreFooter: LoadMoreFooter?
    /// The card that goes on top of the others when they're stacked. The grid starts scrolled to it.
    let stack: TappedCard?
    /// Whether every card is behind the one in `stack`. Animate this to slide them into the grid.
    let isStacked: Bool
    /// Whether the cards stand for variants, which are in cases, or for cards in general.
    let showsVariants: Bool
    /// What to split the cards into sections by, which can be collapsed.
    let grouping: CardGrouping
    /// The order that the cards are in.
    let sorting: CardSorting
    let onSelect: (TappedCard) -> Void
    /// Called with a card whenever it moves. Doesn't include its image.
    let onMove: (TappedCard) -> Void

    @State private var pages: CardPages
    @State private var collapsedGroups = CollapsedCardGroups()
    /// Whether it's loading the cards for the groups.
    @State private var isLoadingGroups = false
    /// How often the user asked for more cards while they're grouped.
    @State private var groupLoadCount = 0

    init(
        firstPage: ScryfallClient.CardPage,
        hiddenCardID: UUID? = nil,
        isHiddenElsewhere: @escaping (UUID) -> Bool = { _ in false },
        moreFooter: LoadMoreFooter? = nil,
        stack: TappedCard? = nil,
        isStacked: Bool = false,
        showsVariants: Bool = true,
        grouping: CardGrouping = .ungrouped,
        sorting: CardSorting = .mostPopular,
        onSelect: @escaping (TappedCard) -> Void,
        onMove: @escaping (TappedCard) -> Void = { _ in }
    ) {
        self.firstPage = firstPage
        self.hiddenCardID = hiddenCardID
        self.isHiddenElsewhere = isHiddenElsewhere
        self.moreFooter = moreFooter
        self.stack = stack
        self.isStacked = isStacked
        self.showsVariants = showsVariants
        self.grouping = grouping
        self.sorting = sorting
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
        let labels = showsVariants ? Self.labels(of: pages.cards) : [:]
        return ScrollView {
            LazyVGrid(columns: Self.columns, spacing: Self.spacing) {
                if grouping == .ungrouped {
                    items(for: pages.cards, labels: labels)
                } else {
                    ForEach(grouping.groups(of: pages.cards, sorting: sorting)) { group in
                        section(for: group, labels: labels)
                    }
                }
            }
            .padding(.horizontal)
            // Not a footer of the grid, because the grid would include its height when it guesses how tall
            // the rows are. After scrolling quickly, that would keep the last row out of reach.
            footer
            moreFooter
        }
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: firstPage.data.map(\.id)) {
            withAnimation {
                pages = CardPages(firstPage: firstPage)
            }
        }
        .task(id: groupLoadCount) {
            guard grouping != .ungrouped else { return }
            isLoadingGroups = true
            await pages.loadMore(upTo: Self.groupedCardCount)
            isLoadingGroups = false
        }
    }

    private func section(for group: CardResultGroup, labels: [UUID: GradedCardDetails]) -> some View {
        let isExpanded = !collapsedGroups.contains(group.id)
        return Section {
            if isExpanded {
                items(for: group.cards, labels: labels)
            }
        } header: {
            CardGroupHeader(
                name: group.name ?? "",
                quantity: group.cards.count,
                selectedQuantity: 0,
                isExpanded: isExpanded
            ) {
                withAnimation {
                    collapsedGroups.toggle(group.id)
                }
            }
        }
    }

    private func items(
        for cards: [ScryfallClient.CardResult],
        labels: [UUID: GradedCardDetails]
    ) -> some View {
        ForEach(cards) { card in
            CardGridItem(
                card: card,
                label: labels[card.id],
                // It was just the card where it was tapped.
                startsWithoutCase: isStacked && card.id == stack?.card.id
                    && stack?.label == nil && stack?.frame.isEmpty == false,
                placeholder: card.id == stack?.card.id ? stack?.image : nil
            ) { frame, image in
                onSelect(TappedCard(card: card, frame: frame, image: image, label: labels[card.id]))
            } onMove: { frame in
                onMove(TappedCard(card: card, frame: frame, label: labels[card.id]))
            }
            .opacity(isHidden(card) ? 0 : 1)
            .visualEffect { [stackFrame = isStacked ? stack?.frame : nil] content, proxy in
                content.offset(Self.offset(from: proxy.frame(in: .global), to: stackFrame))
            }
            .zIndex(card.id == stack?.card.id ? 1 : 0)
            .onAppear {
                if grouping == .ungrouped, card.id == pages.cards.last?.id {
                    Task { await pages.loadMore() }
                }
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if pages.didFailToLoadMore {
            Button("Couldn’t load more. Try again.") {
                if grouping == .ungrouped {
                    Task { await pages.loadMore() }
                } else {
                    groupLoadCount += 1
                }
            }
            .padding()
        } else if isLoadingGroups, pages.hasMore {
            ProgressView()
                .padding()
        } else if grouping != .ungrouped, pages.hasMore {
            Button("Load More Cards") {
                groupLoadCount += 1
            }
            .padding()
        }
    }

    /// By the card's ID. The ones in the same row are equally tall.
    private static func labels(of cards: [ScryfallClient.CardResult]) -> [UUID: GradedCardDetails] {
        var labels: [UUID: GradedCardDetails] = [:]
        for start in stride(from: 0, to: cards.count, by: columns.count) {
            let row = cards[start..<min(start + columns.count, cards.count)].map { card in
                (id: card.id, label: GradedCardDetails(variant: card))
            }
            let labelLineCount = row.map(\.label.labelLineCount).max() ?? 1
            for (id, label) in row {
                labels[id] = label
                labels[id]?.labelLineCount = labelLineCount
            }
        }
        return labels
    }

    private func isHidden(_ card: ScryfallClient.CardResult) -> Bool {
        // Stacked cards would show through the glass of the one on top.
        card.id == hiddenCardID || isHiddenElsewhere(card.id) || (isStacked && card.id != stack?.card.id)
    }

    nonisolated private static func offset(from frame: CGRect, to stackFrame: CGRect?) -> CGSize {
        guard let stackFrame, !stackFrame.isEmpty else { return .zero }
        return CGSize(width: stackFrame.minX - frame.minX, height: stackFrame.minY - frame.minY)
    }
}
