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
                .navigationTitle("Collection")
                .navigationDestination(for: CollectionNode.self) { node in
                    CollectionNodeList(parent: node)
                        .navigationTitle(node.name)
                }
        }
        // Not in the lists, because adding a card can replace the list that it was added from.
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .card(let destination): AddCardView(destination: destination)
            case .node(let kind, let parent): NodeFormView(adding: kind, to: parent)
            case .edit(let node): NodeFormView(editing: node)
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
