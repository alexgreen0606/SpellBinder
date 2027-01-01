import SwiftUI

/// Round glass buttons that lower and raise a number. Holding one down keeps changing it.
struct GlassStepper: View {
    /// What the number is, for VoiceOver.
    let title: LocalizedStringResource
    @Binding var value: Int
    let range: ClosedRange<Int>

    /// How often the user changed the number. The number itself can also change in other ways, like when a form loads.
    @State private var changeCount = 0

    var body: some View {
        HStack(spacing: 8) {
            button("Decrease \(title)", systemImage: "minus", step: -1)
            button("Increase \(title)", systemImage: "plus", step: 1)
        }
        .buttonRepeatBehavior(.enabled)
        .sensoryFeedback(.selection, trigger: changeCount)
    }

    private func button(
        _ label: LocalizedStringKey,
        systemImage: String,
        step: Int
    ) -> some View {
        Button {
            // Has to use the latest value, because holding the button down repeats this same closure.
            let newValue = value + step
            if range.contains(newValue) {
                value = newValue
                changeCount += 1
            }
        } label: {
            Label(label, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .fontWeight(.medium)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .circle)
        .disabled(!range.contains(value + step))
    }
}
