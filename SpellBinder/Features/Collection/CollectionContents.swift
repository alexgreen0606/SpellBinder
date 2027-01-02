import SwiftUI

/// How much there is in a node, or on a page with nodes and cards.
struct CollectionContents {
    /// How many nodes of each kind are directly inside. If there are filters, only the ones with a matching card anywhere inside.
    private(set) var nodeCounts: [CollectionKind?: Int] = [:]
    /// How many copies there are of all the cards directly inside.
    private(set) var cardCount = 0
    /// What every copy of every card is worth in US dollars, including the ones in nodes further inside. Leaves out cards without
    /// a price, and is `nil` if there's nothing to add up.
    private(set) var value: Decimal?
    /// Whether there's any card, here or further inside.
    private var hasCards = false

    var isEmpty: Bool { nodeCounts.isEmpty && cardCount == 0 }

    /// Only counts the cards that match the filters, if there are any.
    init(of node: CollectionNode, filters: CardFilters, prices: CardPrices) {
        self.init(of: node, matching: Self.matcher(for: filters), prices: prices)
    }

    /// For nodes and cards that are shown together, which already have to match the filters. The filters are for what's inside
    /// the nodes.
    /// - Parameter canOverlap: Whether some of them can be inside the others, like among search results. Each card still only
    ///   counts once toward the value.
    init(
        nodes: [CollectionNode],
        cards: [CollectionCard],
        canOverlap: Bool,
        filters: CardFilters,
        prices: CardPrices
    ) {
        let matcher = Self.matcher(for: filters)
        let insideNodes = canOverlap ? Set(nodes.flatMap { ($0.children ?? []).withDescendants }) : []
        let coveredNodes = canOverlap ? insideNodes.union(nodes) : []
        for node in nodes {
            nodeCounts[node.kind, default: 0] += 1
            if !insideNodes.contains(node) {
                add(CollectionContents(of: node, matching: matcher, prices: prices).value)
            }
        }
        for card in cards {
            cardCount += card.quantity
            let isInNode = !coveredNodes.isEmpty && card.container.map(coveredNodes.contains) ?? false
            if !isInNode {
                add(prices.value(of: card))
            }
        }
        hasCards = cardCount > 0
    }

    private init(of node: CollectionNode, matching matcher: CardFilterMatcher?, prices: CardPrices) {
        for card in node.cards ?? [] where matcher?.matches(prices.filterable(card)) ?? true {
            hasCards = true
            cardCount += card.quantity
            add(prices.value(of: card))
        }
        for child in node.children ?? [] {
            let contents = CollectionContents(of: child, matching: matcher, prices: prices)
            // Without filters, empty nodes count too.
            guard matcher == nil || contents.hasCards else { continue }
            hasCards = hasCards || contents.hasCards
            nodeCounts[child.kind, default: 0] += 1
            add(contents.value)
        }
    }

    /// `nil` if there are no filters.
    private static func matcher(for filters: CardFilters) -> CardFilterMatcher? {
        filters.activeCount > 0 ? CardFilterMatcher(filters) : nil
    }

    private mutating func add(_ value: Decimal?) {
        guard let value else { return }
        self.value = (self.value ?? 0) + value
    }
}

extension CardPrices {
    /// What all the copies are worth together.
    fileprivate func value(of card: CollectionCard) -> Decimal? {
        price(of: card).map { $0 * Decimal(card.quantity) }
    }

    /// The same for every card in a group. `nil` if none of them has a price.
    func value(of group: CardGroup) -> Decimal? {
        let values = group.stacks.lazy.flatMap(\.copies).compactMap { self.value(of: $0) }
        return values.isEmpty ? nil : values.reduce(0, +)
    }
}

/// The number of nodes of each kind, then the number of cards. Nothing if there's nothing inside.
struct CollectionCountsView: View {
    let contents: CollectionContents

    var body: some View {
        if !contents.isEmpty {
            HStack(spacing: 10) {
                ForEach(CollectionKind.allCases, id: \.self) { kind in
                    if let count = contents.nodeCounts[kind] {
                        CountLabel(count: count, name: kind.name, image: Image(systemName: kind.systemImage))
                    }
                }
                if contents.cardCount > 0 {
                    CountLabel(cardCount: contents.cardCount)
                }
            }
        }
    }
}

/// What the cards are worth, in as little space as possible. Nothing if that's unknown.
struct CollectionValueView: View {
    let contents: CollectionContents

    var body: some View {
        if let value = contents.value {
            Text(value, format: .cardValue)
                .monospacedDigit()
                .lineLimit(1)
                .accessibilityLabel("Value: \(value, format: .currency(code: "USD"))")
        }
    }
}

/// A chip that says what's on a page: how many nodes and cards, and what they're worth, including everything further inside. While the
/// cards of a group are right below it, it's about that group instead.
struct CollectionContentsChip: View {
    let nodes: [CollectionNode]
    let cards: [CollectionCard]
    /// Whether these are search results, which can be inside each other.
    let isSearching: Bool
    let filters: CardFilters
    let visibleGroup: VisibleCardGroup
    /// The same as for a `VisibleGroupChip`.
    let groupSummary: (CardGroup.ID) -> CardGroupSummary?
    let onTapGroup: (CardGroup.ID) -> Void

    @Environment(CardPrices.self) private var prices

    var body: some View {
        let contents = CollectionContents(
            nodes: nodes,
            cards: cards,
            canOverlap: isSearching,
            filters: filters,
            prices: prices
        )
        VisibleGroupChip(
            visibleGroup: visibleGroup,
            summary: groupSummary,
            onTap: onTapGroup,
            hasPlaceholder: !contents.isEmpty
        ) {
            HStack(spacing: 10) {
                CollectionCountsView(contents: contents)
                CollectionValueView(contents: contents)
            }
        }
    }
}
