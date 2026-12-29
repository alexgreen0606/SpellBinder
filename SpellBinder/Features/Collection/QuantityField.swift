import SwiftUI

/// A number of copies in a pill of its own, next to the buttons that change it. Looks like a row of a grouped form.
///
/// Can't go in one of the form's own rows unless those reach the edges of the screen. They would clip the glass buttons
/// to the section's rounded corners.
struct QuantityField<Label: View>: View {
    /// What the number is, for VoiceOver.
    let title: LocalizedStringResource
    @Binding var quantity: Int
    let range: ClosedRange<Int>
    @ViewBuilder let label: Label

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            LabeledContent {
                Text(quantity, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    // Rolls the digits up or down to the new number.
                    .contentTransition(.numericText(value: Double(quantity)))
                    .animation(reduceMotion ? nil : .snappy, value: quantity)
            } label: {
                label
            }
            .padding(.horizontal, FormRowStyle.inset)
            .frame(maxWidth: .infinity, minHeight: FormRowStyle.height)
            .background(FormRowStyle.background, in: .rect(cornerRadius: FormRowStyle.cornerRadius))
            .accessibilityElement(children: .combine)
            GlassStepper(title: title, value: $quantity, range: range)
        }
        .font(.body)
        // Section headers dim the primary style.
        .foregroundStyle(Color.primary)
    }
}
