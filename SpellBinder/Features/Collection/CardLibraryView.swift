import SwiftData
import SwiftUI

struct CollectionView: View {
    private struct RefreshID: Equatable {
        let cardCount: Int
        let isActive: Bool
    }

    @Environment(CollectionNavigator.self) private var navigator
    @Environment(CardPrices.self) private var prices
    @Environment(\.scenePhase) private var scenePhase
    @Query private var cards: [CollectionCard]
    // For the top level, which isn't a node that could store them.
    @AppStorage("cardSorting") private var sorting = CardSorting()
    @AppStorage("cardGrouping") private var grouping = CardGrouping.ungrouped

    var body: some View {
        @Bindable var navigator = navigator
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
        .toolbarTitleDisplayMode(.inline)
        // Keeps the title on the left, next to the back button.
        .toolbarRole(.editor)
    }
}

#Preview {
    CollectionView()
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
