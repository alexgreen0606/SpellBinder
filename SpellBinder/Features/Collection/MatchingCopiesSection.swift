import SwiftData
import SwiftUI

/// The places in a library that already have copies of a card in the same finish and language, with buttons to change how many each has.
/// Collapsed until the user opens it. Takes up no space if there are none.
struct MatchingCopiesSection: View {
    /// The copies in one place. Doesn't change along with them, unlike a `CollectionCardStack`.
    private struct Row: Identifiable {
        let id: CollectionCardStack.ID
        let place: CardPlace
        let quantity: Int
    }

    /// Keeps the latest rows without updating the view.
    private final class RowStorage {
        var rows: [Row] = []
    }

    let copyID: CollectionCard.CopyID
    let library: CardLibrary
    /// The new quantities of the stacks that the user changed. They aren't saved here.
    @Binding var changedQuantities: [CollectionCardStack.ID: Int]
    /// Whether to keep showing the same copies, even if there are different ones now.
    let isFrozen: Bool

    @Query private var printings: [CollectionCard]
    @State private var isExpanded = false
    @State private var storage = RowStorage()

    init(
        copyID: CollectionCard.CopyID,
        library: CardLibrary,
        changedQuantities: Binding<[CollectionCardStack.ID: Int]>,
        isFrozen: Bool = false
    ) {
        self.copyID = copyID
        self.library = library
        _changedQuantities = changedQuantities
        self.isFrozen = isFrozen
        _printings = Query(filter: CollectionCard.isPrinting(withID: copyID.printingID))
    }

    /// The ones from before it was frozen, if it is.
    private var rows: [Row] {
        if !isFrozen {
            storage.rows = CollectionCardStack.stacks(matching: copyID, in: library, among: printings).map { stack in
                Row(id: stack.id, place: stack.card.place, quantity: stack.quantity)
            }
        }
        return storage.rows
    }

    var body: some View {
        let rows = rows
        if !rows.isEmpty {
            Section {
                if isExpanded {
                    ForEach(rows) { row in
                        let name = row.place.name
                        QuantityField(
                            title: "Quantity in \(name)",
                            quantity: quantity(of: row),
                            // None removes the card from there. Imports can have more copies than forms usually allow.
                            range: 0...max(CardForm.maxQuantity, row.quantity)
                        ) {
                            DestinationLabel(place: row.place)
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } header: {
                CardGroupHeader(
                    name: library == .collection
                        ? String(localized: "Matching owned copies")
                        : String(localized: "Matching listed copies"),
                    quantity: rows.reduce(0) { $0 + quantity(of: $1).wrappedValue },
                    selectedQuantity: 0,
                    isExpanded: isExpanded
                ) {
                    withAnimation {
                        isExpanded.toggle()
                    }
                }
                // Section headers already dim their content, and this dims itself.
                .foregroundStyle(Color.primary)
                .padding(.horizontal)
                .listRowInsets(EdgeInsets())
            }
            // Otherwise the section's rounded corners would cut off the buttons.
            .listSectionMargins(.horizontal, 0)
        }
    }

    private func quantity(of row: Row) -> Binding<Int> {
        Binding {
            changedQuantities[row.id] ?? row.quantity
        } set: { quantity in
            changedQuantities[row.id] = quantity
        }
    }
}
