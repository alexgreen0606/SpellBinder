import SwiftData
import SwiftUI

/// A sheet for changing a card in the collection or the lists, along with every other copy of it in the same place: which
/// printing it is, how many copies there are, and where they're kept.
///
/// The card flies back to its place in the list while the sheet closes, unless that isn't on screen anymore.
struct EditCardView: View {
    private enum Phase {
        case loading, loaded, failed
    }

    /// Has to be kept in one place, in one language.
    let stack: CollectionCardStack
    /// The ID of the stack that the sheet was opened from, which can have fewer copies.
    private let shownID: UUID
    private let maxQuantity: Int
    /// Brings the card to its place in the form.
    private let flight: CardFlight?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var phase = Phase.loading
    @State private var draft: CardDraft
    @State private var isSearching = false
    /// Whether the sheet is about to close. Nothing should read `stack` from then on, because some of its copies may have been
    /// deleted.
    @State private var isClosing = false
    /// Takes the card out of the form when the sheet closes.
    @State private var cardPresenter = CardPresenter(allowsAdding: false)
    /// The image of the last card that loaded in the form.
    @State private var loadedImage: (cardID: UUID, image: Image)?

    init(
        editing stack: CollectionCardStack,
        shownAs shownID: UUID,
        flight: CardFlight? = nil
    ) {
        self.stack = stack
        self.shownID = shownID
        // Imports can have more copies than the form usually allows.
        maxQuantity = max(CardForm.maxQuantity, stack.quantity)
        self.flight = flight
        _draft = State(
            initialValue: CardDraft(
                finish: stack.card.finish,
                language: stack.card.language,
                quantity: stack.quantity,
                destination: stack.card.place
            )
        )
    }

    private var canConfirm: Bool {
        // The chosen card isn't visible while searching for another one.
        phase == .loaded && draft.card != nil && !isSearching && !isClosing
    }

    /// Whether closing the sheet would lose anything.
    private var hasChanges: Bool {
        guard let newCard = draft.card else { return false }
        let card = stack.card
        return newCard.id != card.printingID
            || draft.finish != card.finish
            || draft.language != card.language
            || draft.quantity != stack.quantity
            || draft.destination != card.place
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Edit Card")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close, action: cancel)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm, action: save)
                            .disabled(!canConfirm)
                    }
                }
        }
        .softToolbars()
        .interactiveDismissDisabled()
        .allowsHitTesting(!isClosing)
        .task {
            await load()
        }
    }

    /// What to show in the form until the card loads. `nil` if it can't, because nobody knows which printing it is.
    private var loadingItem: LargeCardItem? {
        isClosing || stack.card.printingID == nil ? nil : stack.largeCardItem(with: prices)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        // The form is there from the start, so that the card already has a place while the sheet slides in.
        case .loading, .loaded:
            CardForm(
                draft: $draft,
                isSearching: $isSearching,
                maxQuantity: maxQuantity,
                loadingItem: loadingItem,
                flight: flight,
                isClosing: isClosing,
                cardPresenter: cardPresenter,
                onImageLoad: { loadedImage = ($0.id, $1) }
            )
            .allowsHitTesting(phase == .loaded)
        case .failed:
            LoadFailedView {
                await load()
            }
        }
    }

    /// Loads the printing, because the app doesn't store everything that the form needs.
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
        let hasChanges = hasChanges
        // Goes first, so that the form doesn't show any of the changes.
        isClosing = true
        let originalPlace = stack.card.place
        var copies = stack.copies
        if hasChanges {
            prices.update(from: [card])
            // Doesn't animate, because the card can't fly to a place that's still moving.
            copies = stack.update(to: card, with: draft, in: modelContext)
            CollectionCard.shareFavorites(in: draft.destination.library, context: modelContext)
            // Autosaving can take a while. If this fails, it still tries again.
            try? modelContext.save()
        }
        close(flyingTo: copies.first { $0.uuid == shownID } ?? copies.last)
        if draft.destination != originalPlace {
            navigator.notify(.move, cardCount: draft.quantity, to: [draft.destination])
        }
    }

    private func cancel() {
        // Another printing would turn into the old one on the way.
        let isSamePrinting = draft.card != nil && draft.card?.id == stack.card.printingID
        let copy = stack.copies.first { $0.uuid == shownID }
        isClosing = true
        close(flyingTo: isSamePrinting && !isSearching ? copy : nil)
    }

    /// Closes the sheet. The card flies to `copy` if that's on screen, unless the card is still on its way into the form.
    private func close(flyingTo copy: CollectionCard?) {
        guard let copy, let item = draft.item, flight?.isFlying != true else {
            dismiss()
            return
        }
        let image = loadedImage?.cardID == item.id ? loadedImage?.image : nil
        Task {
            await navigator.close(cardPresenter, flying: item, image: image, to: copy) { dismiss() }
        }
    }
}

private extension CollectionCardStack {
    /// Returns the copies that are left. If they moved, they may have joined others, which it returns instead.
    func update(
        to newCard: ScryfallClient.CardResult,
        with draft: CardDraft,
        in context: ModelContext
    ) -> [CollectionCard] {
        setQuantity(draft.quantity, in: context).map { copy in
            copy.setPrinting(newCard, finish: draft.finish, language: draft.language)
            return copy.move(copy.quantity, to: draft.destination, in: context)
        }
    }
}
