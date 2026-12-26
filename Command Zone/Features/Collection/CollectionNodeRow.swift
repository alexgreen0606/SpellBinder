import SwiftData
import SwiftUI

/// A node in the collection, with a summary of what's directly inside it and the value of every card in it.
/// Swiping it asks whether to delete it.
struct CollectionNodeRow: View {
    /// The space that the list leaves above and below a row's content.
    private static let verticalInset: CGFloat = 15

    let node: CollectionNode
    /// The global frame of the list, including the parts behind the bars.
    let listFrame: CGRect

    @Environment(CardPrices.self) private var prices
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    @State private var height: CGFloat = 0
    /// The edge of the delete confirmation that points at the row. `nil` lets the system decide.
    @State private var confirmationArrowEdge: Edge?
    /// How much room the confirmation needs above or below the row.
    @ScaledMetric private var confirmationHeight = 260.0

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
                    .background {
                        // Points at the icon, but is as tall as the row so that it doesn't cover any of it.
                        Color.clear
                            .frame(height: height + 2 * Self.verticalInset)
                            .deletePopover(
                                deletion,
                                isPresented: $isConfirmingDeletion,
                                arrowEdge: confirmationArrowEdge
                            ) { deletion in
                                withAnimation {
                                    deletion.perform(in: modelContext)
                                }
                            }
                    }
            }
            Spacer(minLength: 0)
            if !dynamicTypeSize.isAccessibilitySize {
                value
                    .layoutPriority(1)
            }
        }
        // As tall as a row with a summary. In shorter ones, the swipe's button is a pill instead of a circle.
        .frame(minHeight: 38)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height
        } action: { height in
            self.height = height
        }
        .onGeometryChange(for: Edge?.self) { [listFrame, confirmationHeight] geometry in
            let frame = geometry.frame(in: .global)
            // Goes below the row if it fits there, or else above it.
            if listFrame.maxY - frame.maxY >= confirmationHeight {
                return .top
            }
            return frame.minY - listFrame.minY >= confirmationHeight ? .bottom : nil
        } action: { edge in
            confirmationArrowEdge = edge
        }
        .swipeActions(edge: .trailing) {
            // Doesn't have the destructive role, because the row would disappear before the user confirms.
            Button("Delete", systemImage: "trash") {
                deletion = CollectionDeletion(of: CollectionItems(nodes: [node]))
                isConfirmingDeletion = true
            }
            .labelStyle(.iconOnly)
            .tint(.red)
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
