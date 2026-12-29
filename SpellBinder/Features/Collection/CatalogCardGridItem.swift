import SwiftUI

/// Cards to look through that don't have to be the user's own, like the ones in a set. Each stack stands for a printing.
struct CardCatalog {
    let printing: (CollectionCardStack) -> ScryfallClient.CardResult?
    /// Called with the card that was tapped, the image of its front if that has loaded, and what its label says.
    let onOpen: (ScryfallClient.CardResult, Image?, GradedCardDetails) -> Void
    /// Adds a card to something.
    let onAdd: (ScryfallClient.CardResult) -> Void
}

/// A card from a catalog, in a case that says its set, its number, and what it's worth.
///
/// Tapping it opens it, and holding it opens a menu to add it. While it can be selected, tapping it does that instead, and
/// there's no menu.
struct CatalogCardGridItem: View {
    let printing: ScryfallClient.CardResult
    let catalog: CardCatalog
    /// How many copies are selected, or `nil` while they can't be. Never more than one.
    let selectedQuantity: Binding<Int>?
    /// The most prices of any card in the same row.
    let labelLineCount: Int

    /// The image of the card's front, if it has loaded.
    @State private var image: Image?
    private var labelHeight = GradedCardLabelHeight()

    init(
        printing: ScryfallClient.CardResult,
        catalog: CardCatalog,
        selectedQuantity: Binding<Int>?,
        labelLineCount: Int
    ) {
        self.printing = printing
        self.catalog = catalog
        self.selectedQuantity = selectedQuantity
        self.labelLineCount = labelLineCount
    }

    private var isSelected: Bool { (selectedQuantity?.wrappedValue ?? 0) > 0 }

    private var details: GradedCardDetails {
        var details = GradedCardDetails(variant: printing)
        details.labelLineCount = labelLineCount
        return details
    }

    private var addTitle: String { String(localized: "Add Card") }

    var body: some View {
        ContextMenuContainer(
            outline: GradedCardShape(),
            isEnabled: selectedQuantity == nil,
            height: { [labelHeight = labelHeight(lineCount: labelLineCount)] width in
                GradedCardMetrics.caseHeight(forWidth: width, labelHeight: labelHeight)
            }
        ) {
            UIMenu(children: [
                UIAction(title: addTitle, image: UIImage(systemName: "plus")) { _ in
                    catalog.onAdd(printing)
                },
            ])
        } content: {
            Button {
                if let selectedQuantity {
                    selectedQuantity.wrappedValue = isSelected ? 0 : 1
                } else {
                    catalog.onOpen(printing, image, details)
                }
            } label: {
                gradedCard
            }
            // Without this, tapping anywhere in the row would tap every card in it.
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityActions {
                // There's no menu while selecting either.
                if selectedQuantity == nil {
                    Button(addTitle) { catalog.onAdd(printing) }
                }
            }
        }
    }

    private var gradedCard: some View {
        GradedCard(
            details: details,
            isSelected: selectedQuantity.map { $0.wrappedValue > 0 }
        ) {
            CardSidesView(
                name: printing.printedName,
                url: printing.images?.normal,
                back: printing.back,
                isInSlot: true,
                onLoad: { image = $0 }
            )
        }
        // Leaves its space empty while the card is on its way to its details.
        .cardSource(printing.id)
    }
}
