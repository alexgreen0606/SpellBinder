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

    var body: some View {
        HStack(alignment: .top, spacing: CardGrid.spacing) {
            ForEach(stacks) { stack in
                CollectionCardGridItem(
                    stack: stack,
                    selectedQuantity: selectedQuantity(of: stack),
                    showsQuantity: true
                )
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

/// A card in the collection. Tapping it shows it large, so it needs `cardCarousel`. Holding it opens
/// a menu to edit or delete it.
///
/// While it can be selected, tapping it only selects one copy, or deselects all of them, and there's no
/// menu. If there are several copies, a selected card shows how many are, between buttons to select more or
/// fewer.
struct CollectionCardGridItem: View {
    /// Everything that this counts, edits, and deletes.
    let stack: CollectionCardStack
    /// How many copies are selected, or `nil` while they can't be.
    var selectedQuantity: Binding<Int>?
    /// Whether there's a badge with the number of copies. Only makes sense in the place where they're kept.
    var showsQuantity = false

    @Environment(\.modelContext) private var modelContext
    @Environment(CardPresenter.self) private var presenter
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var image: Image?
    @State private var badgeSize = CGSize.zero
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false

    private var card: CollectionCard { stack.card }

    private var quantity: Int { stack.quantity }

    private var isSelected: Bool { (selectedQuantity?.wrappedValue ?? 0) > 0 }

    private var deleteTitle: String {
        quantity > 1 ? String(localized: "Remove \(quantity) Copies") : String(localized: "Remove Card")
    }

    /// Why these copies can't be edited together, which only happens among the crown jewels.
    private var editingProblem: String? {
        if !stack.isInOnePlace {
            return String(localized: "Copies are in different places")
        }
        return stack.isInOneLanguage ? nil : String(localized: "Copies are in different languages")
    }

    var body: some View {
        ContextMenuContainer(
            outline: BadgedGradedCardShape(badgeSize: showsQuantity && quantity > 1 ? badgeSize : nil),
            isEnabled: selectedQuantity == nil
        ) {
            UIMenu(children: [
                UIAction(
                    title: String(localized: "Edit"),
                    subtitle: editingProblem,
                    image: UIImage(systemName: "pencil"),
                    attributes: editingProblem == nil ? [] : .disabled
                ) { _ in
                    edit()
                },
                UIAction(
                    title: deleteTitle,
                    image: UIImage(systemName: "trash"),
                    attributes: .destructive
                ) { _ in
                    confirmDeletion()
                },
            ])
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
                if selectedQuantity == nil {
                    if editingProblem == nil {
                        Button("Edit", action: edit)
                    }
                    Button(deleteTitle, action: confirmDeletion)
                }
            }
            // Not in the label, because buttons don't work inside another button.
            .overlay(alignment: .bottom) {
                selectedCopiesStepper
                    .animation(.smooth(duration: 0.25), value: isSelected)
            }
        }
        .deleteConfirmation(deletion, isPresented: $isConfirmingDeletion) { deletion in
            withAnimation {
                deletion.perform(in: modelContext)
            }
        }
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
            details: stack.details(with: prices, showsQuantity: showsQuantity),
            isSelected: selectedQuantity.map { $0.wrappedValue > 0 },
            onBadgeResize: { badgeSize = $0 }
        ) {
            CardImageView(name: card.printedName, url: card.imageURL) { newImage in
                image = newImage
            }
        }
        // Leaves its space empty while the card is shown large.
        .cardSource(card.uuid)
    }

    private func edit() {
        navigator.sheet = .editCard(stack)
    }

    private func confirmDeletion() {
        let items = CollectionItems(
            copies: stack.copies.map { CollectionItems.Copies(card: $0, quantity: $0.quantity) }
        )
        deletion = CollectionDeletion(of: items)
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
            .padding(4)
            .frame(width: 44, height: 44)
            .glassBackground(in: .circle, isInteractive: false)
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
