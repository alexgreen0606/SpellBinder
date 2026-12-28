import SwiftData
import SwiftUI

/// A sheet for adding a card to the collection. Shows the card there once it's added.
struct AddCardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var draft: CardDraft
    @State private var isSearching = true
    /// Whether the card is in the collection, and the sheet is about to close.
    @State private var isAdded = false
    /// The card whose variants to start with.
    private let startingCard: TappedCard?
    /// Brings that card to its place among them.
    private let flight: CardFlight?

    /// Starts with `destination` as the place to add to, or the top level of the collection if it's `nil`. Starts with the
    /// variants of `card` to choose from, or with an empty search if it's `nil`.
    init(destination: CollectionNode?, card: TappedCard? = nil, flight: CardFlight? = nil) {
        var draft = CardDraft(destination: destination)
        // Stays this one if the user doesn't choose another.
        draft.card = card?.card
        _draft = State(initialValue: draft)
        startingCard = card
        self.flight = flight
    }

    private var canConfirm: Bool {
        // The chosen card isn't visible while searching for another one.
        draft.card != nil && !isSearching && !isAdded
    }

    var body: some View {
        NavigationStack {
            CardForm(
                draft: $draft,
                isSearching: $isSearching,
                startingCard: startingCard,
                flight: flight
            )
                .navigationTitle("Add Card")
                .toolbarTitleDisplayMode(.inline)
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
        .allowsHitTesting(!isAdded)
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
        isAdded = true
        Task {
            // Otherwise the list would visibly jump to the card after the sheet closes.
            await navigator.waitUntilRevealed()
            dismiss()
        }
    }
}

#Preview {
    AddCardView(destination: nil)
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
