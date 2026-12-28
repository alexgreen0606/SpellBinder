import SwiftData
import SwiftUI

extension View {
    /// Lets `presenter` show cards large in the place where they're kept, with buttons to edit and delete them. `items`
    /// are what it shows of the `stacks`.
    func collectionCardCarousel(
        _ presenter: CardPresenter,
        stacks: @escaping () -> [CollectionCardStack],
        items: @escaping () -> [CardCarouselItem]
    ) -> some View {
        modifier(CollectionCardCarousel(presenter: presenter, stacks: stacks, items: items))
    }
}

private struct CollectionCardCarousel: ViewModifier {
    let presenter: CardPresenter
    let stacks: () -> [CollectionCardStack]
    let items: () -> [CardCarouselItem]

    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator

    func body(content: Content) -> some View {
        content.cardCarousel(
            presenter,
            actions: CardCarouselActions(
                onEdit: { card, flight in
                    if let stack = stack(with: card.item.id) {
                        navigator.sheet = .editCard(stack, flight: flight)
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
            ),
            items: items
        )
    }

    private func stack(with id: UUID) -> CollectionCardStack? {
        stacks().first { $0.id == id }
    }
}
