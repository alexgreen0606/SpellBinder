import SwiftData
import SwiftUI

/// A sheet for adding a card to the collection or the lists. Once it's added, the card flies to its place while the sheet
/// closes, if that's on the screen that the sheet was opened from. Can also change how many copies each place already has of the same card.
struct AddCardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var draft: CardDraft
    @State private var isSearching: Bool
    /// The new quantities of copies that are already somewhere. Can include ones that no longer match the draft.
    @State private var changedQuantities: [CollectionCardStack.ID: Int] = [:]
    /// Whether the card was added, and the sheet is about to close.
    @State private var isAdded = false
    /// Takes the card out of the form once it's added.
    @State private var cardPresenter = CardPresenter(allowsAdding: false)
    /// The image of the last card that loaded in the form.
    @State private var loadedImage: (cardID: UUID, image: Image)?
    /// It doesn't zoom back into the button if it zoomed out of one.
    @State private var slideDown = SheetSlideDown()
    /// The card whose variants to start with.
    private let startingCard: TappedCard?
    /// Those variants, if they're already known.
    private let knownPrintings: CardVariantPicker.KnownPrintings?
    /// Brings that card to its place among them.
    private let flight: CardFlight?
    /// Called once the card is added.
    private let onAdd: () -> Void
    /// Whether there's another sheet behind this one, which the card shouldn't fly over.
    private let isAboveSheet: Bool

    /// Starts with `destination` as the place to add to. Starts with the variants of `card` to choose from, or with an
    /// empty search if it's `nil`.
    ///
    /// The search is for the name that `card` shows, unless there are `knownPrintings`. “SpongeBob SquarePants” then starts with
    /// “Jodah, the Unifier”.
    init(
        destination: CardPlace,
        card: TappedCard? = nil,
        knownPrintings: CardVariantPicker.KnownPrintings? = nil,
        flight: CardFlight? = nil,
        isAboveSheet: Bool = false
    ) {
        var draft = CardDraft(destination: destination)
        // Stays this one if the user doesn't choose another.
        draft.card = card?.card
        _draft = State(initialValue: draft)
        _isSearching = State(initialValue: true)
        startingCard = card
        self.knownPrintings = knownPrintings
        self.flight = flight
        onAdd = {}
        self.isAboveSheet = isAboveSheet
    }

    /// Starts with `card` already chosen.
    init(adding card: ScryfallClient.CardResult, onAdd: @escaping () -> Void) {
        var draft = CardDraft(destination: CardPlace(topLevelOf: .collection))
        draft.card = card
        _draft = State(initialValue: draft)
        _isSearching = State(initialValue: false)
        startingCard = nil
        knownPrintings = nil
        flight = nil
        self.onAdd = onAdd
        isAboveSheet = false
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
                knownPrintings: knownPrintings,
                flight: flight,
                changedQuantities: $changedQuantities,
                isClosing: isAdded,
                cardPresenter: cardPresenter,
                onImageLoad: { loadedImage = ($0.id, $1) }
            )
                .navigationTitle("Add Card")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            slideDown.prepare()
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
        .slidesDown(with: slideDown)
        .interactiveDismissDisabled()
        .allowsHitTesting(!isAdded)
        .onAppear {
            // Its button would close what's behind this.
            navigator.notice = nil
        }
    }

    private func add() {
        guard let card = draft.card, let item = draft.item else { return }
        // Goes first, so that the form doesn't show any of the changes.
        isAdded = true
        updateMatchingCopies()
        let addedCard = CollectionCard.add(
            card,
            finish: draft.finish,
            language: draft.language,
            quantity: draft.quantity,
            to: draft.destination,
            in: modelContext
        )
        CollectionCard.shareFavorites(in: draft.destination.library, context: modelContext)
        prices.update(from: [card])
        // Autosaving can take a while. If this fails, it still tries again.
        try? modelContext.save()
        onAdd()
        let close = { [draft] in
            slideDown.prepare()
            dismiss()
            navigator.notify(.add, cardCount: draft.quantity, to: [draft.destination])
        }
        guard !isAboveSheet else {
            close()
            return
        }
        let image = loadedImage?.cardID == card.id ? loadedImage?.image : nil
        Task {
            await navigator.close(cardPresenter, flying: item, image: image, to: addedCard, close: close)
        }
    }

    /// Changes the quantities of the copies that the form shows, if they're different. Do this before adding any.
    private func updateMatchingCopies() {
        guard !changedQuantities.isEmpty, let copyID = draft.copyID else { return }
        let printings = FetchDescriptor(predicate: CollectionCard.isPrinting(withID: copyID.printingID))
        let stacks = CollectionCardStack.stacks(
            matching: copyID,
            in: draft.destination.library,
            among: (try? modelContext.fetch(printings)) ?? []
        )
        for stack in stacks {
            if let quantity = changedQuantities[stack.id], quantity != stack.quantity {
                stack.setQuantity(quantity, in: modelContext)
            }
        }
    }
}

#Preview {
    AddCardView(destination: CardPlace(topLevelOf: .collection))
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
