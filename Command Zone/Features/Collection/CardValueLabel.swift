import SwiftUI

/// What a card is worth, or a note that nobody knows.
struct CardValueLabel: View {
    /// In US dollars.
    let price: Decimal?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let price {
                Text(price, format: .currency(code: "USD"))
                    .font(.headline)
                    // Section headers dim the primary style.
                    .foregroundStyle(Color.primary)
                    .monospacedDigit()
                    // Rolls the digits up or down to the new price.
                    .contentTransition(.numericText(value: NSDecimalNumber(decimal: price).doubleValue))
                    .accessibilityLabel("Value: \(price, format: .currency(code: "USD"))")
            } else {
                Text("No price")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .snappy, value: price)
    }
}
