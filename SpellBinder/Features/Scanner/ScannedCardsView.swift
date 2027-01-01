import SwiftData
import SwiftUI

/// The scanned cards, with a section for each place that they go to. Each card can be changed in the same form as when adding
/// just one, and the ones that weren't recognized can be searched for.
struct ScannedCardsView: View {
    /// A card whose form is open.
    private struct OpenCard: Identifiable {
        let id: UUID
        let draft: CardDraft
        /// What the camera saw, if the card wasn't recognized.
        let picture: Image?
        let flight: CardFlight?
    }

    /// A section that the user is choosing another place for.
    private struct MovedSection: Identifiable {
        let id = UUID()
        let destination: CardPlace
    }

    /// Identifies the chip of a section, for the zoom to the form for choosing another place.
    private enum ChipID: Hashable {
        /// The one that the form zooms out of and back into. Has its own ID, because its place can change in between.
        case opened
        case other(CardPlace)
    }

    let cards: ScannedCards

    /// The places whose cards are hidden.
    @State private var collapsedDestinations: Set<CardPlace> = []
    @State private var movedSection: MovedSection?
    /// The place of the section that the form was last opened for.
    @State private var openedDestination: CardPlace?
    /// How often the user moved a section to another place.
    @State private var moveCount = 0
    @Namespace private var chipNamespace
    @State private var openCard: OpenCard?
    @State private var cardPresenter = CardPresenter(allowsAdding: false)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(cards.sections, id: \.destination) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        let isExpanded = !collapsedDestinations.contains(section.destination)
                        header(
                            for: section.destination,
                            cardCount: section.entries.cardCount,
                            isExpanded: isExpanded
                        )
                        if isExpanded {
                            LazyVGrid(columns: CardGrid.columns, spacing: 16) {
                                ForEach(section.entries, content: entryButton)
                            }
                            .transition(.opacity)
                        }
                    }
                    .transition(.opacity)
                }
                if !cards.unknownCards.isEmpty {
                    unknownCards
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.top, CardGrid.topMargin)
            .padding(.bottom)
        }
        .cardDetails(cardPresenter)
        .sensoryFeedback(.selection, trigger: moveCount)
        .onChange(of: cards.sections.map(\.destination)) { _, destinations in
            // A section that comes back later starts out expanded.
            collapsedDestinations.formIntersection(destinations)
        }
        .sheet(item: $movedSection) { section in
            DestinationForm("Destination", destination: section.destination) { destination in
                // Stays collapsed, unless the cards join others that aren't.
                if collapsedDestinations.contains(section.destination),
                   !cards.sections.contains(where: { $0.destination == destination }) {
                    collapsedDestinations.insert(destination)
                }
                // Not animated, because the form is still in front. It would go back into the old chip otherwise.
                cards.moveAll(from: section.destination, to: destination)
                if destination != section.destination {
                    moveCount += 1
                }
                openedDestination = destination
            }
            .navigationTransition(.zoom(sourceID: ChipID.opened, in: chipNamespace))
        }
        .sheet(item: $openCard, onDismiss: { cards.openEntryID = nil }) { card in
            form(for: card)
        }
    }

    /// Says where the cards below it go. Tapping the place moves all of them, and tapping anywhere else shows or hides them.
    private func header(for destination: CardPlace, cardCount: Int, isExpanded: Bool) -> some View {
        // No spacing, because the second button starts right after the first.
        HStack(spacing: 0) {
            DestinationButton(
                place: destination,
                sourceID: destination == openedDestination ? ChipID.opened : .other(destination),
                namespace: chipNamespace
            ) {
                openedDestination = destination
                movedSection = MovedSection(destination: destination)
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint("Changes where these cards go")
            // Only long names get cut off.
            .layoutPriority(1)
            Button {
                withAnimation {
                    _ = isExpanded
                        ? collapsedDestinations.insert(destination).inserted
                        : collapsedDestinations.remove(destination) != nil
                }
            } label: {
                // Looks like the headers of card groups.
                HStack {
                    Text(cardCount, format: .number)
                        .font(.subheadline)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(cardCount)))
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .foregroundStyle(.secondary)
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                .contentShape(.rect)
            }
            .accessibilityLabel("Cards: \(cardCount)")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .sensoryFeedback(.selection, trigger: isExpanded)
        }
        .buttonStyle(.plain)
    }

    private func entryButton(_ entry: ScannedCards.Entry) -> some View {
        Button {
            open(entry)
        } label: {
            if let card = entry.draft.card {
                GradedCard(details: details(of: entry)) {
                    CardSidesView(
                        name: card.printedName,
                        url: card.images?.normal,
                        back: card.back,
                        shimmers: true,
                        isInSlot: true
                    )
                }
            }
        }
        .buttonStyle(.plain)
        .cardSource(entry.id)
        .contentShape(.contextMenuPreview, GradedCardShape())
        .contextMenu {
            removeButton(entry.id)
        }
        .transition(.opacity)
    }

    private var unknownCards: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Not Recognized")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Tap a card to search for it. The rest won’t be added.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: CardGrid.columns, spacing: CardGrid.spacing) {
                ForEach(cards.unknownCards) { card in
                    Button {
                        openCard = OpenCard(
                            id: card.id,
                            draft: CardDraft(destination: cards.destination),
                            picture: card.picture,
                            flight: nil
                        )
                    } label: {
                        card.picture
                            .resizable()
                            .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                            .clipShape(CardShape())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Unknown Card")
                    .contentShape(.contextMenuPreview, CardShape())
                    .contextMenu {
                        removeButton(card.id)
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private func removeButton(_ id: UUID) -> some View {
        Button("Remove", systemImage: "trash", role: .destructive) {
            withAnimation {
                cards.remove(id)
            }
        }
    }

    // MARK: - Changing a card

    private func details(of entry: ScannedCards.Entry) -> GradedCardDetails {
        guard let card = entry.draft.card else { preconditionFailure("Every entry has a card") }
        var details = GradedCardDetails(copyOf: card, finish: entry.draft.finish, language: entry.draft.language)
        details.quantity = entry.draft.quantity
        return details
    }

    /// The card moves from the grid to its place in the form.
    private func open(_ entry: ScannedCards.Entry) {
        guard var item = entry.draft.item else { return }
        cards.openEntryID = entry.id
        // The same printing can be here more than once.
        item.id = entry.id
        cardPresenter.fly(item, image: nil, label: details(of: entry)) { _, flight in
            openCard = OpenCard(id: entry.id, draft: entry.draft, picture: nil, flight: flight)
        }
    }

    private func form(for card: OpenCard) -> some View {
        ScannedCardForm(draft: card.draft, picture: card.picture, flight: card.flight) { draft in
            withAnimation {
                if card.picture == nil {
                    cards.update(card.id, with: draft)
                } else {
                    cards.identify(card.id, as: draft)
                }
            }
        } onRemove: {
            withAnimation {
                cards.remove(card.id)
            }
        }
    }
}

/// A sheet for changing a scanned card before it's added, or for choosing which one it is if it wasn't recognized.
private struct ScannedCardForm: View {
    /// What the camera saw, if the card wasn't recognized.
    let picture: Image?
    /// Brings the card to its place in the form.
    let flight: CardFlight?
    let onSave: (CardDraft) -> Void
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: CardDraft
    @State private var isSearching: Bool
    @State private var cardPresenter = CardPresenter(allowsAdding: false)

    init(
        draft: CardDraft,
        picture: Image?,
        flight: CardFlight?,
        onSave: @escaping (CardDraft) -> Void,
        onRemove: @escaping () -> Void
    ) {
        self.picture = picture
        self.flight = flight
        self.onSave = onSave
        self.onRemove = onRemove
        _draft = State(initialValue: draft)
        _isSearching = State(initialValue: draft.card == nil)
    }

    var body: some View {
        NavigationStack {
            CardForm(
                draft: $draft,
                isSearching: $isSearching,
                flight: flight,
                cardPresenter: cardPresenter
            )
            .safeAreaInset(edge: .top) {
                // Shows what to search for.
                if let picture, isSearching {
                    picture
                        .resizable()
                        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                        .clipShape(CardShape())
                        .frame(height: 150)
                        .accessibilityLabel("Unknown Card")
                }
            }
            .navigationTitle(picture == nil ? "Edit Card" : "Find Card")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        onSave(draft)
                        dismiss()
                    }
                    // The chosen card isn't visible while searching for another one.
                    .disabled(draft.card == nil || isSearching)
                }
                if !isSearching {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Remove Card", systemImage: "trash", role: .destructive) {
                            onRemove()
                            dismiss()
                        }
                    }
                }
            }
        }
        .softToolbars()
        .interactiveDismissDisabled()
    }
}
