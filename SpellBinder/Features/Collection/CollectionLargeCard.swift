import SwiftData
import SwiftUI

extension View {
    /// Lets `presenter` show any card in `groups` large in the place where it's kept, with buttons to favorite, edit,
    /// and delete it. The user can swipe through all of them, so leave out the groups that are collapsed.
    func collectionLargeCard(
        _ presenter: CardPresenter,
        library: CardLibrary,
        groups: @escaping () -> [CardGroup]
    ) -> some View {
        modifier(CollectionLargeCard(presenter: presenter, library: library, groups: groups))
    }
}

private struct CollectionLargeCard: ViewModifier {
    let presenter: CardPresenter
    let library: CardLibrary
    let groups: () -> [CardGroup]

    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator

    func body(content: Content) -> some View {
        content.largeCard(
            presenter,
            actions: LargeCardActions(
                library: library,
                setFavorite: { cardID, isFavorite in
                    stack(with: cardID)?.setFavorite(isFavorite, in: modelContext)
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
        ) {
            pages
        }
    }

    private var pages: LargeCardPages {
        let groups = groups()
        let stacks = Dictionary(groups.flatMap(\.stacks).map { ($0.id, $0) }) { first, _ in first }
        return LargeCardPages(
            pages: groups.flatMap { group in
                group.stacks.enumerated().map { index, stack in
                    LargeCardPages.Page(id: stack.id, column: index % CollectionCardGridRow.columnCount)
                }
            },
            isFavorite: { stacks[$0]?.isFavorite ?? false }
        ) { cardID in
            stacks[cardID]?.largeCardItem(with: prices, showsQuantity: true)
        }
    }

    private func stack(with id: UUID) -> CollectionCardStack? {
        groups().lazy.flatMap(\.stacks).first { $0.id == id }
    }
}
