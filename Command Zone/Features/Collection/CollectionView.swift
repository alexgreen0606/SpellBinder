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
    @State private var navigator = CollectionNavigator()

    var body: some View {
        NavigationStack(path: $navigator.path) {
            CollectionNodeList(parent: nil)
                // Only names the back button. The list has its own titles.
                .navigationTitle("Collection")
                .toolbar(removing: .title)
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: CollectionNode.self) { node in
                    CollectionNodeList(parent: node)
                        .navigationTitle(node.name)
                        .toolbarTitleDisplayMode(.large)
                }
        }
        // Not in the lists, because adding a card can replace the list that it was added from.
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .card(let destination): AddCardView(destination: destination)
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

#Preview {
    CollectionView()
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
}
