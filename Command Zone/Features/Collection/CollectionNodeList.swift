import SwiftData
import SwiftUI

/// Everything directly inside a node, or at the top level of the collection: nodes first, then cards.
/// Tapping a node opens it, and dragging one moves it among the others. Tapping a card shows it large.
struct CollectionNodeList: View {
    /// By name, then printing.
    private static let cardOrder = [
        SortDescriptor(\CollectionCard.printedName),
        SortDescriptor(\CollectionCard.setName),
        SortDescriptor(\CollectionCard.collectorNumber),
        SortDescriptor(\CollectionCard.finishName),
        SortDescriptor(\CollectionCard.languageCode),
    ]

    /// `nil` for the top level.
    let parent: CollectionNode?

    @Environment(\.modelContext) private var modelContext
    @AppStorage(CollectionLayout.storageKey) private var layout = CollectionLayout.list
    @Environment(CollectionNavigator.self) private var navigator
    @Query private var nodes: [CollectionNode]
    @Query private var cards: [CollectionCard]
    @State private var cardPresenter = CollectionCardPresenter()

    init(parent: CollectionNode?) {
        self.parent = parent
        _nodes = Query(filter: CollectionNode.isChild(of: parent))
        _cards = Query(filter: CollectionCard.isInside(parent), sort: Self.cardOrder)
    }

    var body: some View {
        let sortedNodes = nodes.inManualOrder()
        ScrollViewReader { reader in
            List {
                Section {
                    ForEach(sortedNodes) { node in
                        NavigationLink(value: node) {
                            CollectionNodeRow(node: node)
                        }
                    }
                    .onMove { source, destination in
                        sortedNodes.move(from: source, to: destination)
                        try? modelContext.save()
                    }
                }
                switch layout {
                case .list: cardRows
                case .grid: cardGrid
                }
            }
            .task(id: revealedCardIndex) {
                await scrollToRevealedCard(with: reader)
            }
        }
        .collectionCardDetail(cardPresenter, cards: cards)
        .overlay {
            if nodes.isEmpty, cards.isEmpty {
                ContentUnavailableView(
                    "No Cards Yet",
                    systemImage: parent?.systemImage ?? "books.vertical"
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                CollectionLayoutButton()
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            // The top level isn't a node, so there's nothing to edit.
            if let parent {
                ToolbarItem(placement: .primaryAction) {
                    optionsMenu(for: parent)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                addMenu
            }
        }
    }

    /// Where the card is that this list should scroll to, if it has it.
    private var revealedCardIndex: Int? {
        navigator.revealedCardID.flatMap { id in
            cards.firstIndex { $0.uuid == id }
        }
    }

    private func scrollToRevealedCard(with reader: ScrollViewProxy) async {
        guard let index = revealedCardIndex else { return }
        // The list can only scroll once it has the card's row.
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        switch layout {
        case .list: reader.scrollTo(cards[index].id, anchor: .center)
        case .grid: reader.scrollTo(index - index % CollectionCardGridRow.columnCount, anchor: .center)
        }
        navigator.revealedCardID = nil
    }

    private var cardRows: some View {
        Section {
            ForEach(cards) { card in
                CollectionCardRow(card: card)
            }
        }
    }

    private var cardGrid: some View {
        let columnCount = CollectionCardGridRow.columnCount
        let rowStarts = Array(stride(from: 0, to: cards.count, by: columnCount))
        return Section {
            ForEach(rowStarts, id: \.self) { start in
                CollectionCardGridRow(cards: cards[start...].prefix(columnCount))
                    .padding(.horizontal)
                    .padding(.vertical, 6)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        // Otherwise the section's rounded corners would cut off the cards in its corners.
        .listSectionMargins(.horizontal, 0)
    }

    private func optionsMenu(for node: CollectionNode) -> some View {
        Menu("Options", systemImage: "ellipsis") {
            Button("Edit", systemImage: "pencil") {
                navigator.sheet = .edit(node)
            }
        }
    }

    private var addMenu: some View {
        Menu("Add to Collection", systemImage: "plus") {
            Button("Add Card", systemImage: "rectangle.portrait") {
                navigator.sheet = .card(destination: parent)
            }
            Divider()
            ForEach(CollectionKind.allCases, id: \.self) { kind in
                Button("Add \(kind.name)", systemImage: kind.systemImage) {
                    navigator.sheet = .node(kind, parent: parent)
                }
            }
        }
    }
}
