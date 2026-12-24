import SwiftUI

/// What one copy of a card in the collection is worth.
struct CollectionCardValue: View {
    let card: CollectionCard

    @Environment(CardPrices.self) private var prices

    var body: some View {
        Group {
            if let price = prices.price(of: card) {
                Text(price, format: .cardValue)
                    .monospacedDigit()
                    .accessibilityLabel("Value: \(price, format: .currency(code: "USD"))")
            } else if prices.isKnown(card) {
                Text("No price")
                    .foregroundStyle(.secondary)
            } else {
                // Takes up the same height until the price loads.
                Text(verbatim: "–")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .font(.footnote)
    }
}
