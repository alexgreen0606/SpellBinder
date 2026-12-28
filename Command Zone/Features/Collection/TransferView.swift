import SwiftData
import SwiftUI

/// A sheet for moving nodes and cards to another place in the collection.
struct TransferView: View {
    let items: CollectionItems
    /// Where the items are now, or `nil` for the top level of the collection.
    let source: CollectionNode?
    let onTransfer: () -> Void

    @Environment(\.modelContext) private var modelContext

    init(items: CollectionItems, from source: CollectionNode?, onTransfer: @escaping () -> Void) {
        self.items = items
        self.source = source
        self.onTransfer = onTransfer
    }

    var body: some View {
        DestinationForm(
            "Transfer \(items.noun.localizedCapitalized)",
            origin: DestinationChip(place: source, subtitle: "\(items.count) \(items.noun)"),
            source: DestinationForm.Place(node: source),
            // A node can't go inside itself.
            excludedNodes: items.nodes
        ) { destination in
            withAnimation {
                items.move(to: destination, in: modelContext)
                onTransfer()
            }
        }
    }
}

private extension CollectionItems {
    /// Moves the nodes below the ones that are already in `destination`, in the same order as before.
    /// `destination` is `nil` for the top level of the collection.
    func move(to destination: CollectionNode?, in context: ModelContext) {
        let siblings = try? context.fetch(
            FetchDescriptor(predicate: CollectionNode.isChild(of: destination))
        )
        var sortedSiblings = (siblings ?? []).inManualOrder()
        for node in nodes.inManualOrder() {
            sortedSiblings.place(node, at: sortedSiblings.count)
            sortedSiblings.append(node)
            node.parent = destination
        }
        for copies in copies {
            copies.card.move(copies.quantity, to: destination, in: context)
        }
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
    }
}

#Preview {
    TransferView(items: CollectionItems(), from: nil) {}
        .modelContainer(for: CollectionNode.self, inMemory: true)
}
