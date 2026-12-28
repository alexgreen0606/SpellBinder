import SwiftData
import SwiftUI

/// The app's top-level tab bar. Tabs show icons only; their names are exposed to VoiceOver.
struct RootView: View {
    init() {
        NavigationTitleStyle.apply()
    }

    var body: some View {
        TabView {
            Tab {
                CollectionView()
            } label: {
                Image(systemName: "books.vertical")
                    .accessibilityLabel("Collection")
            }

            Tab {
                DecksView()
            } label: {
                Image(systemName: "square.stack")
                    .accessibilityLabel("Decks")
            }

            Tab {
                ListsView()
            } label: {
                Image(systemName: "rectangle.grid.3x2")
                    .accessibilityLabel("Lists")
            }

            Tab(role: .search) {
                SearchView()
            } label: {
                Image(systemName: "magnifyingglass")
                    .accessibilityLabel("Search")
            }
        }
        // Selecting the search tab turns the tab bar into a search field and opens the keyboard.
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.onScrollDown)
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
