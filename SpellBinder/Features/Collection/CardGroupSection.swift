import SwiftData
import SwiftUI

/// A row with cards or their header, for lists to scroll to.
enum CardGridRowID: Hashable {
    case groupHeader(CardGroup.ID)
    /// The one that starts with the card at this index of a group.
    case cards(groupID: CardGroup.ID, start: Int)
}

/// A section of a list with the cards in a group. Can be collapsed if the group has a name.
///
/// Tapping a card shows it large, so the list needs `largeCard`, unless there's a `catalog`.
struct CardGroupSection<Header: View>: View {
    let group: CardGroup
    @Binding var collapsedGroups: CollapsedCardGroups
    /// How many copies of each card are selected, or `nil` while they can't be.
    let selection: Binding<[CollectionCard.ID: Int]>?
    /// Whether there's nothing above the cards, not even a header.
    let isAtTop: Bool
    /// `nil` for the user's own cards.
    var catalog: CardCatalog?
    /// Goes above the section.
    @ViewBuilder let header: Header

    var body: some View {
        let columnCount = CollectionCardGridRow.columnCount
        let isExpanded = !collapsedGroups.contains(group)
        let rowStarts = Array(stride(from: 0, to: group.stacks.count, by: columnCount))
        Section {
            Group {
                if let name = group.name {
                    // A row instead of the section's header, because the list can't scroll to those.
                    CardGroupHeader(
                        name: name,
                        quantity: group.quantity,
                        selectedQuantity: selectedQuantity,
                        isExpanded: isExpanded
                    ) {
                        withAnimation {
                            collapsedGroups.toggle(group)
                        }
                    }
                    // Lines up with the cards.
                    .padding(.horizontal)
                    .id(CardGridRowID.groupHeader(group.id))
                }
                if isExpanded {
                    ForEach(rowStarts, id: \.self) { start in
                        CollectionCardGridRow(
                            // The list can still ask for a row right after its cards are deleted.
                            stacks: group.stacks.dropFirst(start).prefix(columnCount),
                            selection: selection,
                            catalog: catalog
                        )
                        .padding(.horizontal)
                        // The list's margin is already enough above the first row.
                        .padding(.top, isAtTop && start == 0 ? 0 : 6)
                        .padding(.bottom, 6)
                        .id(CardGridRowID.cards(groupID: group.id, start: start))
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            // Each card has its own toggle.
            .selectionDisabled()
        } header: {
            header
        }
        // Otherwise the section's rounded corners would cut off the cards in its corners.
        .listSectionMargins(.horizontal, 0)
        .listSectionSpacing(group.name == nil ? .default : .custom(8))
    }

    private var selectedQuantity: Int {
        guard let selection = selection?.wrappedValue else { return 0 }
        return group.stacks.lazy.flatMap(\.copies).reduce(0) { $0 + (selection[$1.id] ?? 0) }
    }
}

extension ScrollViewProxy {
    /// Goes back to the start after the cards were sorted or grouped in another way.
    func scrollToFirstCard(of groups: [CardGroup]) async {
        guard let group = groups.first else { return }
        let row = group.name == nil
            ? CardGridRowID.cards(groupID: group.id, start: 0)
            : .groupHeader(group.id)
        // The list doesn't scroll while its rows are changing.
        try? await Task.sleep(for: .milliseconds(50))
        withAnimation {
            scrollTo(row, anchor: .top)
        }
    }
}
