import SwiftData
import SwiftUI

struct CollectionView: View {
    private struct RefreshID: Equatable {
        let cardCount: Int
        let isActive: Bool
    }

    @Environment(CardPrices.self) private var prices
    @Environment(\.scenePhase) private var scenePhase
    @Query private var cards: [CollectionCard]
    // For the top level, which isn't a node that could store them.
    @AppStorage("cardSorting") private var sorting = CardSorting()
    @AppStorage("cardGrouping") private var grouping = CardGrouping.ungrouped
    @State private var navigator = CollectionNavigator()

    var body: some View {
        NavigationStack(path: $navigator.path) {
            CollectionNodeList(parent: nil, sorting: $sorting, grouping: $grouping)
                // Only names the back button. The list has its own titles.
                .navigationTitle("Collection")
                .toolbar(removing: .title)
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: CollectionNode.self) { node in
                    CollectionNodePage(node: node)
                }
        }
        // Not in the lists, because adding a card can replace the list that it was added from.
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .card(let destination): AddCardView(destination: destination)
            case .editCard(let stack): EditCardView(editing: stack)
            case .node(let kind, let parent): NodeFormView(adding: kind, to: parent)
            case .edit(let node): NodeFormView(editing: node)
            case .manaBoxImport(let destination): ManaBoxImportView(destination: destination)
            }
        }
        .environment(navigator)
        // Loads the price of every card, because each node shows the value of everything inside it.
        .task(id: RefreshID(cardCount: cards.count, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await prices.refresh(for: cards)
        }
    }
}

/// Everything inside a node, with its cards in the node's own order and groups.
///
/// Reads those in its own body, so that the list gets the new ones when they change.
private struct CollectionNodePage: View {
    let node: CollectionNode

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let sorting = node.cardSorting
        let grouping = node.cardGrouping
        CollectionNodeList(
            parent: node,
            sorting: Binding {
                sorting
            } set: { newSorting in
                node.cardSorting = newSorting
                // Autosaving can take a while. If this fails, it still tries again.
                try? modelContext.save()
            },
            grouping: Binding {
                grouping
            } set: { newGrouping in
                node.cardGrouping = newGrouping
                try? modelContext.save()
            }
        )
        .navigationTitle(node.name)
        .toolbarTitleDisplayMode(.large)
    }
}

#Preview {
    CollectionView()
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
}
