import SwiftData
import SwiftUI

/// A sheet for changing a card in the collection, along with every copy that's shown together with it: which
/// printing it is, how many copies there are, and where they're kept.
struct EditCardView: View {
    private enum Phase {
        case loading, loaded, failed
    }

    /// Has to be kept in one place, in one language.
    let stack: CollectionCardStack
    /// Brings the card to its place in the form.
    private let flight: CardFlight?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @State private var phase = Phase.loading
    @State private var draft: CardDraft
    @State private var isSearching = false

    init(editing stack: CollectionCardStack, flight: CardFlight? = nil) {
        self.stack = stack
        self.flight = flight
        _draft = State(
            initialValue: CardDraft(
                finish: stack.card.finish,
                language: stack.card.language,
                quantity: stack.quantity,
                destination: stack.card.container
            )
        )
    }

    private var canConfirm: Bool {
        // The chosen card isn't visible while searching for another one.
        phase == .loaded && draft.card != nil && !isSearching
    }

    /// Whether closing the sheet would lose anything.
    private var hasChanges: Bool {
        guard let newCard = draft.card else { return false }
        let card = stack.card
        return newCard.id != card.printingID
            || draft.finish != card.finish
            || draft.language != card.language
            || draft.quantity != stack.quantity
            || draft.destination != card.container
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Edit Card")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm, action: save)
                            .disabled(!canConfirm)
                    }
                }
        }
        .softToolbars()
        .interactiveDismissDisabled(isSearching || hasChanges)
        .task {
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemGroupedBackground), ignoresSafeAreaEdges: .all)
        case .loaded:
            CardForm(
                draft: $draft,
                isSearching: $isSearching,
                // Imports can have more copies than the form usually allows.
                maxQuantity: max(CardForm.maxQuantity, stack.quantity),
                flight: flight
            )
        case .failed:
            LoadFailedView {
                await load()
            }
        }
    }

    /// Loads the printing, because the collection doesn't store everything that the form needs.
    private func load() async {
        phase = .loading
        do {
            var card: ScryfallClient.CardResult?
            if let id = stack.card.printingID {
                card = try await ScryfallClient.cards(ids: [id]).first
            }
            guard !Task.isCancelled else { return }
            if let card {
                draft.card = card
                // Choosing a card resets these.
                draft.finish = stack.card.finish
                draft.language = stack.card.language
            } else {
                // Nobody knows which printing it is, so the user has to find it.
                isSearching = true
            }
            phase = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }

    private func save() {
        guard let card = draft.card else { return }
        if hasChanges {
            prices.update(from: [card])
            withAnimation {
                stack.update(to: card, with: draft, in: modelContext)
            }
            // Autosaving can take a while. If this fails, it still tries again.
            try? modelContext.save()
        }
        dismiss()
    }
}

private extension CollectionCardStack {
    /// Copies keep the date that they were added. Only the ones that were added last become more or fewer.
    func update(to newCard: ScryfallClient.CardResult, with draft: CardDraft, in context: ModelContext) {
        let addedQuantity = draft.quantity - quantity
        let removedQuantities = quantities(upTo: max(-addedQuantity, 0))
        copies.first?.quantity += max(addedQuantity, 0)
        for copy in copies {
            let removedQuantity = removedQuantities[copy.id] ?? 0
            guard removedQuantity < copy.quantity else {
                context.delete(copy)
                continue
            }
            copy.quantity -= removedQuantity
            copy.setPrinting(newCard, finish: draft.finish, language: draft.language)
            copy.move(copy.quantity, to: draft.destination, in: context)
        }
    }
}
