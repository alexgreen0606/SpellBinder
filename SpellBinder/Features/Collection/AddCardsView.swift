import SwiftData
import SwiftUI

/// A sheet for choosing where to add several cards of a set at once. Looks like the one for moving cards.
///
/// Adds one copy of each in its default finish.
struct AddCardsView: View {
    let set: ScryfallClient.CardSet
    let cards: [ScryfallClient.CardResult]
    let onAdd: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator

    var body: some View {
        DestinationForm(
            "Add Cards",
            origin: DestinationChip(set: set, subtitle: String(localized: "\(cards.count) cards")),
            destination: CardPlace(topLevelOf: .collection)
        ) { destination in
            add(to: destination)
            withAnimation {
                onAdd()
            }
            navigator.notify(.add, cardCount: cards.count, to: [destination])
        }
    }

    private func add(to destination: CardPlace) {
        // Has to be the same for every card, so that they're sorted by name when they're sorted by date.
        let date = Date.now
        for card in cards {
            CollectionCard.add(
                card,
                finish: card.defaultFinish,
                language: card.language,
                quantity: 1,
                dateAdded: date,
                to: destination,
                in: modelContext
            )
        }
        CollectionCard.shareFavorites(in: destination.library, context: modelContext)
        // Autosaving can take a while. If this fails, it still tries again.
        try? modelContext.save()
    }
}
