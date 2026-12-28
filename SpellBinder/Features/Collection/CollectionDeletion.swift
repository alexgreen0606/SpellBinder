import SwiftData
import SwiftUI

/// Items to delete, and what to ask before that. Deleting a node also deletes everything inside it.
///
/// The text says that nodes are deleted, but that cards are removed. If there are both, it says that they're deleted.
///
/// Decides the text right away, because the models can't be read anymore once they're deleted.
struct CollectionDeletion {
    let title: String
    let message: String
    let buttonTitle: String

    private let items: CollectionItems

    init(of items: CollectionItems) {
        self.items = items

        let nodes = items.nodes
        let copies = items.copies
        let noun = items.noun
        let warning = String(localized: "This can't be undone.")
        let quantity = items.cardCount

        if let node = nodes.first, nodes.count == 1, copies.isEmpty {
            title = String(localized: "Delete \(noun) \"\(node.name)\"?")
            buttonTitle = String(localized: "Delete \(noun.localizedCapitalized)")
        } else if let card = Self.onlyCard(in: copies), nodes.isEmpty {
            let ownedQuantity = Self.ownedQuantity(of: copies)
            if ownedQuantity == 1 {
                title = String(localized: "Remove card \"\(card.printedName)\"?")
                buttonTitle = String(localized: "Remove Card")
            } else {
                title = quantity == ownedQuantity
                    ? String(localized: "Remove all \(quantity) copies of \"\(card.printedName)\"?")
                    : String(localized: "Remove \(quantity) of \(ownedQuantity) copies of \"\(card.printedName)\"?")
                buttonTitle = quantity == 1
                    ? String(localized: "Remove 1 Copy")
                    : String(localized: "Remove \(quantity) Copies")
            }
        } else {
            let summary = "\(items.count.formatted()) \(noun.localizedCapitalized)"
            if nodes.isEmpty {
                title = String(localized: "Remove \(summary)?")
                buttonTitle = String(localized: "Remove \(summary)")
            } else {
                title = String(localized: "Delete \(summary)?")
                buttonTitle = String(localized: "Delete \(summary)")
            }
        }

        let placeCount = Set(copies.map(\.card.container?.uuid)).count
        if nodes.contains(where: { Self.hasContents($0) }) {
            let contents = items.count == 1
                ? String(localized: "Contents within this \(noun) will also be deleted.")
                : String(localized: "Contents within these \(noun) will also be deleted.")
            message = "\(contents) \(warning)"
        } else if nodes.isEmpty, placeCount > 1, Self.onlyCard(in: copies) != nil {
            message = "\(String(localized: "The copies are in \(placeCount) different places.")) \(warning)"
        } else {
            message = warning
        }
    }

    func perform(in context: ModelContext) {
        for node in items.nodes {
            context.delete(node)
        }
        for copies in items.copies {
            copies.card.remove(copies.quantity, in: context)
        }
        try? context.save()
    }

    /// The card that these are all copies of, or `nil` if there are different ones.
    private static func onlyCard(in copies: [CollectionItems.Copies]) -> CollectionCard? {
        guard let card = copies.first?.card else { return nil }
        let isOnlyCard = copies.allSatisfy {
            $0.card.printingID == card.printingID && $0.card.finishName == card.finishName
        }
        return isOnlyCard ? card : nil
    }

    /// How many copies there are in the same places, including ones that were added at other times.
    private static func ownedQuantity(of copies: [CollectionItems.Copies]) -> Int {
        let cards = copies.map(\.card)
        guard let printingID = cards.first?.printingID,
              let printings = try? cards.first?.modelContext?.fetch(
                  FetchDescriptor<CollectionCard>(predicate: #Predicate { $0.printingID == printingID })
              )
        else {
            return cards.reduce(0) { $0 + $1.quantity }
        }
        let copyIDs = Set(cards.map(\.copyID))
        let places = Set(cards.map(\.container?.uuid))
        return printings
            .filter { copyIDs.contains($0.copyID) && places.contains($0.container?.uuid) }
            .reduce(0) { $0 + $1.quantity }
    }

    private static func hasContents(_ node: CollectionNode) -> Bool {
        !(node.children ?? []).isEmpty || !(node.cards ?? []).isEmpty
    }
}

extension View {
    /// Asks whether to delete something. Set `deletion` right before presenting this, and leave it set
    /// afterward so the text doesn't disappear while this closes.
    func deleteConfirmation(
        _ deletion: CollectionDeletion?,
        isPresented: Binding<Bool>,
        onConfirm: @escaping (CollectionDeletion) -> Void
    ) -> some View {
        confirmationDialog(
            deletion?.title ?? "",
            isPresented: isPresented,
            titleVisibility: .visible,
            presenting: deletion
        ) { deletion in
            Button(deletion.buttonTitle, role: .destructive) {
                onConfirm(deletion)
            }
        } message: { deletion in
            Text(deletion.message)
        }
    }

    /// Does the same as `deleteConfirmation`, but lets you choose which of its edges points at the view. The
    /// system decides that for the other one, which can cover what's being deleted.
    func deletePopover(
        _ deletion: CollectionDeletion?,
        isPresented: Binding<Bool>,
        arrowEdge: Edge?,
        onConfirm: @escaping (CollectionDeletion) -> Void
    ) -> some View {
        popover(isPresented: isPresented, arrowEdge: arrowEdge) {
            if let deletion {
                DeletePopoverContent(deletion: deletion) {
                    isPresented.wrappedValue = false
                    onConfirm(deletion)
                }
                // Otherwise it would be a sheet on iPhone.
                .presentationCompactAdaptation(.popover)
            }
        }
    }
}

/// Looks like the system's confirmation dialogs.
private struct DeletePopoverContent: View {
    let deletion: CollectionDeletion
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(deletion.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(deletion.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            // Without this, long text can be cut off.
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            // Otherwise it would have the color of the view that it points at.
            .foregroundStyle(Color.primary)
            Button(role: .destructive, action: onConfirm) {
                Text(deletion.buttonTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            // Gray, with only the text in red.
            .tint(.secondary)
            .foregroundStyle(.red)
        }
        .padding(16)
        .frame(width: 260)
    }
}
