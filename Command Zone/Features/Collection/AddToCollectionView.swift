import SwiftUI

/// A sheet for adding a card, or every card in a set or deck, to the collection.
struct AddToCollectionView: View {
    private enum Category: CaseIterable {
        case card
        case set
        case deck

        var title: LocalizedStringKey {
            switch self {
            case .card: "Card"
            case .set: "Set"
            case .deck: "Deck"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var category = Category.card
    @State private var cardDraft = CardDraft()

    /// There's no destination to choose yet, so nothing can be added.
    private var canConfirm: Bool { false }

    var body: some View {
        NavigationStack {
            content
                #if !os(visionOS)
                // The toolbar items are glass, so they don't need a background behind them.
                .scrollEdgeEffectHidden(true, for: .top)
                #endif
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        categoryPicker
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm) {
                            dismiss()
                        }
                        .disabled(!canConfirm)
                    }
                }
        }
    }

    private var categoryPicker: some View {
        Picker("Add a", selection: $category) {
            ForEach(Category.allCases, id: \.self) { category in
                Text(category.title)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        // Gives each segment more room than its text needs.
        .frame(minWidth: 240)
    }

    @ViewBuilder
    private var content: some View {
        switch category {
        case .card:
            AddCardForm(draft: $cardDraft)
        case .set:
            ContentUnavailableView("Adding Sets Coming Soon", systemImage: "rectangle.stack")
        case .deck:
            ContentUnavailableView("Adding Decks Coming Soon", systemImage: "square.stack")
        }
    }
}

#Preview {
    AddToCollectionView()
}
