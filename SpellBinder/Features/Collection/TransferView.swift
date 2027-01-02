import SwiftData
import SwiftUI

/// A sheet for moving nodes and cards to another place. Only cards can go to another library.
struct TransferView: View {
    let items: CollectionItems
    /// Where the items are now, or a place that they're all somewhere inside of.
    let source: CardPlace
    let onTransfer: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator

    init(items: CollectionItems, from source: CardPlace, onTransfer: @escaping () -> Void) {
        self.items = items
        self.source = source
        self.onTransfer = onTransfer
    }

    var body: some View {
        DestinationForm(
            "Move \(items.noun.localizedCapitalized)",
            origin: DestinationChip(place: source, subtitle: "\(items.count) \(items.noun)"),
            source: source,
            // Some of them aren't directly there yet.
            canChooseSource: items.place != source,
            // A node can't go inside itself.
            excludedNodes: items.nodes
        ) { destination in
            // Before moving them, because copies can join others.
            let description = "\(items.count) \(items.noun)"
            withAnimation {
                items.move(to: destination, in: modelContext)
                onTransfer()
            }
            navigator.notify(.move, description, to: [destination])
        }
    }
}

private extension CollectionItems {
    /// Moves the nodes below the ones that are already in `destination`, in the same order as before.
    func move(to destination: CardPlace, in context: ModelContext) {
        let siblings = try? context.fetch(
            FetchDescriptor(predicate: CollectionNode.isDirectly(at: destination))
        )
        var sortedSiblings = (siblings ?? []).inManualOrder()
        for node in nodes.inManualOrder() where node.place != destination {
            sortedSiblings.place(node, at: sortedSiblings.count)
            sortedSiblings.append(node)
            node.place = destination
        }
        for copies in copies {
            copies.card.move(copies.quantity, to: destination, in: context)
        }
        CollectionCard.shareFavorites(in: destination.library, context: context)
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
    }
}

#Preview {
    TransferView(items: CollectionItems(), from: CardPlace(topLevelOf: .collection)) {}
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CollectionNavigator())
}
