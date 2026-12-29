import SwiftData
import SwiftUI

extension View {
    /// Lets `presenter` show any of `stacks` large in the place where they're kept, with buttons to favorite, edit,
    /// and delete them.
    func collectionLargeCard(
        _ presenter: CardPresenter,
        library: CardLibrary,
        stacks: @escaping () -> [CollectionCardStack]
    ) -> some View {
        modifier(CollectionLargeCard(presenter: presenter, library: library, stacks: stacks))
    }
}

private struct CollectionLargeCard: ViewModifier {
    let presenter: CardPresenter
    let library: CardLibrary
    let stacks: () -> [CollectionCardStack]

    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator

    func body(content: Content) -> some View {
        content.largeCard(
            presenter,
            actions: LargeCardActions(
                library: library,
                isFavorite: { cardID in
                    Binding {
                        stack(with: cardID)?.isFavorite ?? false
                    } set: { isFavorite in
                        stack(with: cardID)?.setFavorite(isFavorite, in: modelContext)
                    }
                },
                onEdit: { card, flight in
                    if let stack = stack(with: card.item.id) {
                        navigator.edit(stack, flight: flight)
                    }
                },
                deletion: { cardID in
                    stack(with: cardID).map { CollectionDeletion(of: $0.items) }
                },
                onDelete: { deletion in
                    withAnimation {
                        deletion.perform(in: modelContext)
                    }
                }
            )
        ) { cardID in
            stack(with: cardID)?.largeCardItem(with: prices, showsQuantity: true)
        }
    }

    private func stack(with id: UUID) -> CollectionCardStack? {
        stacks().first { $0.id == id }
    }
}
