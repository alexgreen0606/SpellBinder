import SwiftData
import SwiftUI

/// A tab with everything in a library.
struct CardLibraryView: View {
    private struct RefreshID: Equatable {
        let cardCount: Int
        let isActive: Bool
    }

    let library: CardLibrary

    @Environment(CollectionNavigator.self) private var navigator
    @Environment(CardPrices.self) private var prices
    @Environment(\.scenePhase) private var scenePhase
    @Query private var cards: [CollectionCard]
    // For the top level, which isn't a node that could store them.
    @AppStorage private var sorting: CardSorting
    @AppStorage private var grouping: CardGrouping
    /// For every node, so that opening one still only shows what matches. Not stored, so that no cards seem to be missing the
    /// next time.
    @State private var filters = CardFilters()
    @State private var searchText = ""

    init(_ library: CardLibrary) {
        self.library = library
        _cards = Query(filter: CollectionCard.isAnywhere(in: library))
        _sorting = AppStorage(wrappedValue: CardSorting(), "cardSorting.\(library.rawValue)")
        _grouping = AppStorage(wrappedValue: .ungrouped, "cardGrouping.\(library.rawValue)")
    }

    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack(path: $navigator[pathIn: library]) {
            CollectionNodeList(
                place: CardPlace(topLevelOf: library),
                sorting: $sorting,
                grouping: $grouping,
                filters: $filters,
                searchText: $searchText
            )
                // Only names the back button. The list has its own titles.
                .navigationTitle(Text(library.name))
                .toolbar(removing: .title)
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: CollectionNode.self) { node in
                    CollectionNodePage(node: node, filters: $filters)
                }
        }
        // Loads the price of every card, because each node shows the value of everything inside it. Filters need everything else.
        .task(id: RefreshID(cardCount: cards.count, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await prices.refresh(for: cards)
        }
    }
}

/// Everything inside a node, with its cards in the node's own order and groups.
///
/// Reads those in its own body, so that the list gets the new ones when they change.
private struct CollectionNodePage: View {
    let node: CollectionNode
    @Binding var filters: CardFilters

    @Environment(\.modelContext) private var modelContext
    @State private var searchText = ""

    var body: some View {
        let sorting = node.cardSorting
        let grouping = node.cardGrouping
        CollectionNodeList(
            place: CardPlace(inside: node),
            sorting: Binding {
                sorting
            } set: { newSorting in
                node.cardSorting = newSorting
                // Autosaving can take a while. If this fails, it still tries again.
                try? modelContext.save()
            },
            grouping: Binding {
                grouping
            } set: { newGrouping in
                node.cardGrouping = newGrouping
                try? modelContext.save()
            },
            filters: $filters,
            searchText: $searchText
        )
        // Names the back button of the next page. The toolbar shows a larger title instead.
        .navigationTitle(node.name)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .title) {
                PageTitle(node.name)
            }
        }
        // Keeps the title on the left, next to the back button.
        .toolbarRole(.editor)
    }
}

#Preview {
    CardLibraryView(.collection)
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
