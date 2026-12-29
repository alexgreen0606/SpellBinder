import SwiftData
import SwiftUI

@main
struct SpellBinderApp: App {
    @State private var prices = CardPrices()
    @State private var flippedCards = FlippedCards()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(prices)
                .environment(flippedCards)
        }
        // Only stored on the device for now. Starts syncing once the target's Code Signing Entitlements
        // setting is `SpellBinder/SpellBinder.entitlements`.
        .modelContainer(for: [CollectionNode.self, CollectionCard.self]) { result in
            if case .success(let container) = result {
                Self.turnFoldersIntoLists(in: container.mainContext)
            }
        }
    }

    // TODO: Delete this and its call once the app has run on every device with folders.
    /// Lists used to be called folders.
    private static func turnFoldersIntoLists(in context: ModelContext) {
        let folders = FetchDescriptor<CollectionNode>(predicate: #Predicate { $0.kindName == "folder" })
        guard let nodes = try? context.fetch(folders), !nodes.isEmpty else { return }
        for node in nodes {
            node.kindName = CollectionKind.list.rawValue
        }
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
    }
}
