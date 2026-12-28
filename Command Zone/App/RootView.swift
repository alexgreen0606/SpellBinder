import SwiftData
import SwiftUI

/// The app's top-level tab bar. Tabs show icons only; their names are exposed to VoiceOver.
struct RootView: View {
    private enum RootTab {
        case collection, decks, lists, search
    }

    @State private var selectedTab = RootTab.collection
    /// Not in the collection's own view, because cards in other tabs can open their places in the collection too.
    @State private var navigator = CollectionNavigator()

    init() {
        NavigationTitleStyle.apply()
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(value: .collection) {
                CollectionView()
            } label: {
                Image(systemName: "books.vertical")
                    .accessibilityLabel("Collection")
            }

            Tab(value: .decks) {
                DecksView()
            } label: {
                Image(systemName: "square.stack")
                    .accessibilityLabel("Decks")
            }

            Tab(value: .lists) {
                ListsView()
            } label: {
                Image(systemName: "rectangle.grid.3x2")
                    .accessibilityLabel("Lists")
            }

            Tab(value: .search, role: .search) {
                SearchView()
            } label: {
                Image(systemName: "magnifyingglass")
                    .accessibilityLabel("Search")
            }
        }
        // Selecting the search tab turns the tab bar into a search field and opens the keyboard.
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.onScrollDown)
        // Not in the collection's lists, because adding a card can replace the list that it was added from.
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .card(let destination, let card, let flight):
                AddCardView(destination: destination, card: card, flight: flight)
            case .editCard(let stack, let flight): EditCardView(editing: stack, flight: flight)
            case .node(let kind, let parent): NodeFormView(adding: kind, to: parent)
            case .edit(let node): NodeFormView(editing: node)
            case .manaBoxImport(let destination): ManaBoxImportView(destination: destination)
            }
        }
        .environment(navigator)
        .onChange(of: navigator.revealedID) {
            if navigator.revealedID != nil {
                selectedTab = .collection
            }
        }
        .softToolbars()
    }
}

extension View {
    /// Avoids hard-edged bands behind the toolbars of every screen in this view. Sheets need their own.
    func softToolbars() -> some View {
        scrollEdgeEffectStyle(.soft, for: .top)
    }
}

#Preview {
    RootView()
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
}
