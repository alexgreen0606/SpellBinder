import SwiftData
import SwiftUI

@main
struct CommandZoneApp: App {
    @State private var prices = CardPrices()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(prices)
        }
        // Only stored on the device for now. Starts syncing once the target's Code Signing Entitlements
        // setting is `Command Zone/CommandZone.entitlements`.
        .modelContainer(for: [CollectionNode.self, CollectionCard.self])
    }
}
