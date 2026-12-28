import SwiftUI

/// The first row of a section with a group of cards. Tapping anywhere on it shows or hides them.
struct CardGroupHeader: View {
    let name: String
    /// How many copies there are in the group.
    let quantity: Int
    /// How many of them are selected. The header mentions it, because they can be hidden.
    let selectedQuantity: Int
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack {
                Text(name)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                count
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            // Like the headers of the list's other sections.
            .font(.headline)
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityAction(.default, onToggle)
        .sensoryFeedback(.selection, trigger: isExpanded)
    }

    private var count: Text {
        selectedQuantity > 0 ? Text("\(selectedQuantity) of \(quantity)") : Text(quantity, format: .number)
    }

    private var accessibilityValue: Text {
        let state = isExpanded ? Text("Expanded") : Text("Collapsed")
        let cards = selectedQuantity > 0
            ? Text("\(selectedQuantity) of \(quantity) selected")
            : Text("Cards: \(quantity)")
        return Text("\(cards), \(state)")
    }
}
