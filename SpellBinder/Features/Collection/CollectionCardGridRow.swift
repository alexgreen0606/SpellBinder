import SwiftData
import SwiftUI

/// Up to three cards of a grid.
///
/// A row of its own, because a list would load every card in a whole grid at once.
struct CollectionCardGridRow: View {
    static let columnCount = CardGrid.columns.count

    let stacks: ArraySlice<CollectionCardStack>
    /// How many copies of each card are selected, or `nil` while they can't be.
    let selection: Binding<[CollectionCard.ID: Int]>?
    /// `nil` for the user's own cards.
    var catalog: CardCatalog?

    var body: some View {
        let labelLineCount = stacks.compactMap { stack in
            catalog?.printing(stack).map { GradedCardDetails(variant: $0).labelLineCount }
        }.max() ?? 1
        HStack(alignment: .top, spacing: CardGrid.spacing) {
            ForEach(stacks) { stack in
                Group {
                    if let catalog {
                        if let printing = catalog.printing(stack) {
                            CatalogCardGridItem(
                                printing: printing,
                                catalog: catalog,
                                selectedQuantity: selectedQuantity(of: stack),
                                labelLineCount: labelLineCount
                            )
                        }
                    } else {
                        CollectionCardGridItem(
                            stack: stack,
                            selectedQuantity: selectedQuantity(of: stack)
                        )
                    }
                }
                .frame(maxWidth: .infinity)
            }
            // Keeps the cards in an incomplete row the same size.
            ForEach(stacks.count..<Self.columnCount, id: \.self) { _ in
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: 0)
            }
        }
    }

    private func selectedQuantity(of stack: CollectionCardStack) -> Binding<Int>? {
        guard let selection else { return nil }
        return Binding {
            stack.copies.reduce(0) { $0 + (selection.wrappedValue[$1.id] ?? 0) }
        } set: { quantity in
            // All at once, so that it only counts as one change.
            var quantities = selection.wrappedValue
            for card in stack.copies {
                quantities[card.id] = nil
            }
            quantities.merge(stack.quantities(upTo: quantity)) { $1 }
            selection.wrappedValue = quantities
        }
    }
}

/// A card in the collection or the lists. Tapping it shows it large, so it needs `largeCard`. Holding it opens
/// a menu to favorite, edit, or delete it. Among the favorites, the menu only opens its details or unfavorites it.
///
/// While it can be selected, tapping it only selects one copy, or deselects all of them, and there's no
/// menu. If there are several copies, a selected card shows how many are, between buttons to select more or
/// fewer.
struct CollectionCardGridItem: View {
    /// Everything that this counts, favorites, edits, and deletes. Has to be kept in one place, unless it's among the
    /// favorites.
    let stack: CollectionCardStack
    /// How many copies are selected, or `nil` while they can't be.
    var selectedQuantity: Binding<Int>?
    /// Whether this is among the favorites, and not in the place where the copies are kept. There's no badge with how many there
    /// are, and they can't be edited or deleted.
    var isAmongFavorites = false

    @Environment(\.modelContext) private var modelContext
    @Environment(CardPresenter.self) private var presenter
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    /// The image of the card's front, if it has loaded.
    @State private var image: Image?
    @State private var badgeSize = CGSize.zero
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    private var labelHeight = GradedCardLabelHeight()

    init(stack: CollectionCardStack, selectedQuantity: Binding<Int>? = nil, isAmongFavorites: Bool = false) {
        self.stack = stack
        self.selectedQuantity = selectedQuantity
        self.isAmongFavorites = isAmongFavorites
    }

    private var card: CollectionCard { stack.card }

    private var quantity: Int { stack.quantity }

    private var isSelected: Bool { (selectedQuantity?.wrappedValue ?? 0) > 0 }

    private var deleteTitle: String {
        quantity > 1 ? String(localized: "Remove \(quantity) Copies") : String(localized: "Remove Card")
    }

    private var favoriteTitle: String {
        card.library.favoriteTitle(isFavorite: stack.isFavorite)
    }

    var body: some View {
        ContextMenuContainer(
            outline: BadgedGradedCardShape(badgeSize: !isAmongFavorites && quantity > 1 ? badgeSize : nil),
            isEnabled: selectedQuantity == nil,
            height: { [labelHeight = labelHeight(lineCount: 1)] width in
                GradedCardMetrics.caseHeight(forWidth: width, labelHeight: labelHeight)
            }
        ) {
            UIMenu(children: menuActions)
        } content: {
            Button {
                if let selectedQuantity {
                    selectedQuantity.wrappedValue = isSelected ? 0 : 1
                } else {
                    presenter.open(card.uuid, image: image)
                }
            } label: {
                gradedCard
            }
            // Without this, tapping anywhere in the row would tap every card in it.
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityValue(selectionDescription)
            .accessibilityActions {
                // There's no menu while selecting either.
                if selectedQuantity == nil {
                    if isAmongFavorites {
                        Button("Card Details", action: openDetails)
                    }
                    Button(favoriteTitle, action: toggleFavorite)
                    if !isAmongFavorites {
                        Button("Edit", action: edit)
                        Button(deleteTitle, action: confirmDeletion)
                    }
                }
            }
            // Not in the label, because buttons don't work inside another button.
            .overlay(alignment: .bottom) {
                selectedCopiesStepper
                    .animation(.smooth(duration: 0.25), value: isSelected)
            }
        }
        .background {
            // Not there until it's needed, because making one for every card slows down scrolling.
            if let deletion {
                Color.clear
                    .deleteConfirmation(deletion, isPresented: $isConfirmingDeletion) { deletion in
                        withAnimation {
                            deletion.perform(in: modelContext)
                        }
                    }
            }
        }
    }

    private var menuActions: [UIAction] {
        let favoriteAction = UIAction(
            title: favoriteTitle,
            image: card.library.favoriteMenuImage(isFavorite: stack.isFavorite)
        ) { _ in
            toggleFavorite()
        }
        guard !isAmongFavorites else {
            return [
                UIAction(title: String(localized: "Card Details"), image: UIImage(systemName: "info.circle")) { _ in
                    openDetails()
                },
                favoriteAction,
            ]
        }
        return [
            favoriteAction,
            UIAction(title: String(localized: "Edit"), image: UIImage(systemName: "pencil")) { _ in
                edit()
            },
            UIAction(
                title: deleteTitle,
                image: UIImage(systemName: "trash"),
                attributes: .destructive
            ) { _ in
                confirmDeletion()
            },
        ]
    }

    @ViewBuilder
    private var selectedCopiesStepper: some View {
        if let selectedQuantity, isSelected, quantity > 1 {
            SelectedCopiesStepper(value: selectedQuantity, range: 0...quantity)
                // Only covers the card, which is at the bottom of its case.
                .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                .padding(GradedCardMetrics.padding)
                .transition(.opacity)
        }
    }

    private var selectionDescription: Text {
        guard let selectedQuantity, isSelected, quantity > 1 else { return Text(verbatim: "") }
        return Text("\(selectedQuantity.wrappedValue) of \(quantity) selected")
    }

    private var gradedCard: some View {
        GradedCard(
            details: stack.details(with: prices, showsQuantity: !isAmongFavorites),
            isSelected: selectedQuantity.map { $0.wrappedValue > 0 },
            // The stepper covers the card instead.
            hidesSelectionMark: isSelected && quantity > 1,
            onBadgeResize: { badgeSize = $0 }
        ) {
            CardSidesView(
                name: card.printedName,
                url: card.imageURL,
                back: card.back,
                isInSlot: true,
                onLoad: { image = $0 }
            )
        }
        // Leaves its space empty while the card is shown large.
        .cardSource(card.uuid)
    }

    private func toggleFavorite() {
        withAnimation {
            stack.setFavorite(!stack.isFavorite, in: modelContext)
        }
    }

    private func edit() {
        navigator.edit(stack)
    }

    private func openDetails() {
        presenter.openDetails(
            of: stack.largeCardItem(with: prices),
            image: image,
            label: stack.details(with: prices)
        )
    }

    private func confirmDeletion() {
        deletion = CollectionDeletion(of: stack.items)
        isConfirmingDeletion = true
    }
}

/// Shows how many copies are selected in the middle of a card, with buttons to select more or fewer along
/// its top and bottom. Holding one down keeps changing it.
private struct SelectedCopiesStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            button("Select One More", systemImage: "plus", step: 1)
            Spacer(minLength: 0)
            button("Select One Fewer", systemImage: "minus", step: -1)
        }
        .buttonRepeatBehavior(.enabled)
        .padding(6)
        .overlay {
            count
        }
    }

    private var count: some View {
        Text(value, format: .number)
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(value)))
            .animation(reduceMotion ? nil : .snappy, value: value)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(.white)
            .padding(4)
            .frame(width: 44, height: 44)
            // The same color as the checkmark of a selected card with just one copy.
            .glassBackground(in: .circle, tint: .accentColor, isInteractive: false)
            // Tapping it deselects the card, like tapping anywhere else on it.
            .allowsHitTesting(false)
            // The card says how many are selected instead.
            .accessibilityHidden(true)
    }

    private func button(
        _ label: LocalizedStringKey,
        systemImage: String,
        step: Int
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let isEnabled = range.contains(value + step)
        return Button {
            // Has to use the latest value, because holding the button down repeats this same closure.
            let newValue = value + step
            if range.contains(newValue) {
                value = newValue
            }
        } label: {
            Label(label, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: 17, weight: .semibold))
                // Glass doesn't always dim disabled buttons enough to notice.
                .opacity(isEnabled ? 1 : 0.35)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .glassBackground(in: shape)
        .disabled(!isEnabled)
    }
}
