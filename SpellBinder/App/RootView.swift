import SwiftData
import SwiftUI

/// The app's top-level tab bar. Tabs show icons only; their names are exposed to VoiceOver.
struct RootView: View {
    private enum RootTab {
        case collection, lists, decks, search

        init(_ library: CardLibrary) {
            self = switch library {
            case .collection: .collection
            case .lists: .lists
            }
        }
    }

    @State private var selectedTab = RootTab.collection
    /// Shared by the collection and the lists, because cards in any tab can open their places in another.
    @State private var navigator = CollectionNavigator()

    init() {
        NavigationTitleStyle.apply()
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(value: .collection) {
                CardLibraryView(.collection)
            } label: {
                libraryLabel(.collection)
            }

            Tab(value: .lists) {
                CardLibraryView(.lists)
            } label: {
                libraryLabel(.lists)
            }

            Tab(value: .decks) {
                DecksView()
            } label: {
                Image(systemName: "square.stack")
                    .accessibilityLabel("Decks")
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
        // Not in a library's own view, because adding a card can replace the list that it was added from.
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .card(let destination, let card): AddCardView(destination: destination, card: card)
            case .chosenCard(let card, let onAdd): AddCardView(adding: card, onAdd: onAdd)
            case .editCard(let stack, let id, let flight): EditCardView(editing: stack, shownAs: id, flight: flight)
            case .node(let kind, let place): NodeFormView(adding: kind, to: place)
            case .edit(let node): NodeFormView(editing: node)
            case .fileImport(let destination): CollectionImportView(destination: destination)
            }
        }
        .environment(navigator)
        .onChange(of: navigator.revealedID) {
            if navigator.revealedID != nil {
                selectedTab = RootTab(navigator.revealedLibrary)
            }
        }
        .softToolbars()
    }

    private func libraryLabel(_ library: CardLibrary) -> some View {
        Image(systemName: library.systemImage)
            .accessibilityLabel(Text(library.name))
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
