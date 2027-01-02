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
        .modelContainer(for: [CollectionNode.self, CollectionCard.self])
    }
}
