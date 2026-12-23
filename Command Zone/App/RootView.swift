import SwiftUI

/// The app's top-level tab bar. Tabs show icons only; their names are exposed to VoiceOver.
struct RootView: View {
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
        #if !os(visionOS)
        // Selecting the search tab turns the tab bar into a search field and opens the keyboard.
        .tabViewSearchActivation(.searchTabSelection)
        #endif
    }
}

#Preview {
    RootView()
}
