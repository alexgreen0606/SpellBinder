import SwiftUI

/// A node in the collection, with a summary of what's directly inside it and the value of every card in it.
struct CollectionNodeRow: View {
    let node: CollectionNode

    @Environment(CardPrices.self) private var prices
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name)
                    summary
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    // There's no room for it next to large text.
                    if dynamicTypeSize.isAccessibilitySize {
                        value
                    }
                }
            } icon: {
                NodeIcon(node: node)
            }
            Spacer(minLength: 0)
            if !dynamicTypeSize.isAccessibilitySize {
                value
                    .layoutPriority(1)
            }
        }
    }

    @ViewBuilder
    private var value: some View {
        if let value = prices.value(of: node) {
            Text(value, format: .currency(code: "USD"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .accessibilityLabel("Value: \(value, format: .currency(code: "USD"))")
        }
    }

    /// The number of nodes of each kind, then the number of cards. Nothing if there's nothing inside.
    @ViewBuilder
    private var summary: some View {
        let children = Dictionary(grouping: node.children ?? [], by: \.kind)
        let cardCount = (node.cards ?? []).reduce(0) { $0 + $1.quantity }
        if !children.isEmpty || cardCount > 0 {
            HStack(spacing: 10) {
                ForEach(CollectionKind.allCases, id: \.self) { kind in
                    if let count = children[kind]?.count {
                        self.count(count, of: kind.name, systemImage: kind.systemImage)
                    }
                }
                if cardCount > 0 {
                    count(cardCount, of: "Cards", systemImage: "rectangle.portrait")
                }
            }
        }
    }

    private func count(
        _ count: Int,
        of name: LocalizedStringResource,
        systemImage: String
    ) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
                .imageScale(.small)
            Text(count, format: .number)
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel("\(name): \(count)")
    }
}
