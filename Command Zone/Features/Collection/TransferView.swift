import SwiftData
import SwiftUI

/// A sheet for moving nodes and cards to another place in the collection.
struct TransferView: View {
    let items: CollectionItems
    /// Where the items are now, or `nil` for the top level of the collection.
    let source: CollectionNode?
    let onTransfer: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    /// The same as `source` until the user chooses another place.
    @State private var destination: CollectionNode?

    init(items: CollectionItems, from source: CollectionNode?, onTransfer: @escaping () -> Void) {
        self.items = items
        self.source = source
        self.onTransfer = onTransfer
        _destination = State(initialValue: source)
    }

    private var hasDestination: Bool { destination != source }

    var body: some View {
        NavigationStack {
            picker(for: DestinationPage(node: nil))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
                .navigationDestination(for: DestinationPage.self, destination: picker)
        }
        .safeAreaBar(edge: .bottom) {
            route
        }
        .softToolbars()
    }

    private func picker(for page: DestinationPage) -> some View {
        DestinationPicker(
            page: page,
            selection: destination,
            title: "Transfer \(items.count) \(items.noun.localizedCapitalized)",
            // A node can't go inside itself.
            excludedNodes: items.nodes
        ) { node in
            withAnimation {
                destination = node
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm, action: transfer)
                    .disabled(!hasDestination)
            }
        }
    }

    /// Where the items are, and where they're going. The page with the chosen place might not be open.
    private var route: some View {
        HStack(spacing: 12) {
            DestinationLabel(node: source)
            Image(systemName: "arrow.right")
                .imageScale(.small)
                .foregroundStyle(.secondary)
                .accessibilityLabel("to")
            if hasDestination {
                DestinationLabel(node: destination)
            } else {
                Text("Choose a Place")
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 20)
        .frame(minHeight: 48)
        .glassBackground(in: .capsule, isInteractive: false)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }

    private func transfer() {
        guard hasDestination else { return }
        withAnimation {
            items.move(to: destination, in: modelContext)
            onTransfer()
        }
        dismiss()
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
