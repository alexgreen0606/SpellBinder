import SwiftUI

/// How cards in the collection are shown. The same everywhere, and remembered between launches.
///
/// The raw values are stored, so they can't change.
enum CollectionLayout: String {
    case list, grid

    static let storageKey = "collectionLayout"
}

/// Switches every list in the collection between showing cards in rows and in a grid.
struct CollectionLayoutButton: View {
    @AppStorage(CollectionLayout.storageKey) private var layout = CollectionLayout.list

    var body: some View {
        // Shows what it switches to.
        switch layout {
        case .list:
            Button("Show as Grid", systemImage: "square.grid.2x2") {
                layout = .grid
            }
        case .grid:
            Button("Show as List", systemImage: "list.bullet") {
                layout = .list
            }
        }
    }
}
