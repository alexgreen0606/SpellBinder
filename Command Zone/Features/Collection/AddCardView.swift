import SwiftData
import SwiftUI

/// A sheet for adding a card to the collection.
struct AddCardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var draft: CardDraft
    @State private var isSearching = true
    @State private var path: [DestinationPage] = []

    /// Starts with `destination` as the place to add to, or the top level of the collection if it's `nil`.
    init(destination: CollectionNode?) {
        _draft = State(initialValue: CardDraft(destination: destination))
    }

    private var canConfirm: Bool {
        // The chosen card isn't visible while searching for another one.
        draft.card != nil && !isSearching
    }

    var body: some View {
        NavigationStack(path: $path) {
            AddCardForm(draft: $draft, isSearching: $isSearching)
                .navigationTitle("Add Card")
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: DestinationPage.self) { page in
                    DestinationPicker(page: page, selection: draft.destination) { node in
                        draft.destination = node
                        path = []
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm, action: add)
                            .disabled(!canConfirm)
                    }
                }
        }
        .softToolbars()
        .interactiveDismissDisabled()
    }

    private func add() {
        guard let card = draft.card else { return }
        let addedCard = CollectionCard.add(
            card,
            finish: draft.finish,
            language: draft.language,
            quantity: draft.quantity,
            to: draft.destination,
            in: modelContext
        )
        prices.update(from: [card])
        // Autosaving can take a while. If this fails, it still tries again.
        try? modelContext.save()
        navigator.reveal(addedCard)
        dismiss()
    }
}

#Preview {
    AddCardView(destination: nil)
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
