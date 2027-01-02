import SwiftUI

/// The header of a group of cards, above them. Tapping anywhere on it shows or hides them.
struct CardGroupHeader: View {
    let summary: CardGroupSummary
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.name)
                        // Like the headers of a list's other sections.
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                    CardGroupCount(summary: summary)
                        .font(.footnote)
                }
                Spacer(minLength: 0)
                if let value = summary.value {
                    Text(value, format: .cardValue)
                        .font(.subheadline)
                        .monospacedDigit()
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                CollapsibleHeaderChevron(isExpanded: isExpanded)
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .collapsibleHeaderButton(
            name: summary.name,
            value: summary.accessibilityValue,
            isExpanded: isExpanded,
            onToggle: onToggle
        )
    }
}

/// The header of a section that isn't about cards. Tapping anywhere on it shows or hides what's below.
struct CollapsibleHeader: View {
    let name: String
    let count: Int
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            CollapsibleHeaderLabel(name: name, count: Text(count, format: .number), isExpanded: isExpanded)
        }
        .collapsibleHeaderButton(
            name: name,
            value: Text("Cards: \(count)"),
            isExpanded: isExpanded,
            onToggle: onToggle
        )
    }
}

private extension View {
    func collapsibleHeaderButton(
        name: String,
        value: Text,
        isExpanded: Bool,
        onToggle: @escaping () -> Void
    ) -> some View {
        buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(Text("\(value), \(isExpanded ? Text("Expanded") : Text("Collapsed"))"))
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityAction(.default, onToggle)
            .sensoryFeedback(.selection, trigger: isExpanded)
    }
}

/// What a header looks like that shows or hides what's below it when it's tapped.
struct CollapsibleHeaderLabel: View {
    let name: String
    let count: Text?
    let isExpanded: Bool

    var body: some View {
        HStack {
            Text(name)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            count
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .layoutPriority(1)
            CollapsibleHeaderChevron(isExpanded: isExpanded)
        }
        // Like the headers of a list's other sections.
        .font(.headline)
        .foregroundStyle(.secondary)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

private struct CollapsibleHeaderChevron: View {
    let isExpanded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .accessibilityHidden(true)
    }
}
