import SwiftUI

/// A card inside a glass case with a label above it, like a professionally graded one. The label has the
/// card's set and value, and a badge hangs over the corner if there are several copies. The glass has a
/// faint rainbow sheen if the card is foil or etched.
struct GradedCard<Card: View>: View {
    let setCode: String
    let collectorNumber: String
    let finish: CardFinish
    /// What one copy is worth in US dollars, if anyone knows.
    let price: Decimal?
    var quantity = 1
    /// Has to have the proportions of `CardShape`.
    @ViewBuilder let card: Card

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: GradedCardMetrics.padding) {
            GradedCardLabel(
                setCode: setCode,
                collectorNumber: collectorNumber,
                finish: finish,
                price: price
            )
            .padding(.horizontal, 2)
            // Any larger, and the label wouldn't fit above the card.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            card
                .accessibilitySortPriority(1)
        }
        .padding(GradedCardMetrics.padding)
        .glassEffect(.regular, in: GradedCardShape())
        // Glass can only be tinted in a single color, so the gradient shines through from behind it.
        .background {
            if finish != .regular {
                FoilSheen()
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: finish)
        .overlay(alignment: .bottomTrailing) {
            if quantity > 1 {
                QuantityBadge(quantity: quantity)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .offset(x: 6, y: 6)
            }
        }
        .contentShape(GradedCardShape())
        .accessibilityElement(children: .combine)
    }
}

enum GradedCardMetrics {
    /// The space around the card, and between it and the label.
    static let padding: CGFloat = 6

    /// Where the card is inside a `GradedCard` with this frame.
    static func cardFrame(in frame: CGRect) -> CGRect {
        let width = max(0, frame.width - 2 * padding)
        let height = width / CardShape.aspectRatio
        return CGRect(
            x: frame.minX + padding,
            y: frame.maxY - padding - height,
            width: width,
            height: height
        )
    }
}

/// The outline of a graded card's case, with corners that scale with its size.
private struct GradedCardShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        // PSA's cases are 80 mm wide. Their corners have a radius of about 2.4 mm, measured from scans.
        Path(roundedRect: rect, cornerRadius: rect.width * 2.4 / 80, style: .circular)
    }
}

/// A dim rainbow in the shape of a graded card's case, like light on a foil card. Its colors lean to the
/// right, and all of them show behind the label.
private struct FoilSheen: View {
    private static let rainbow = LinearGradient(
        // The glass blurs the colors at the edges into their neighbors, so those get more space.
        stops: [
            Gradient.Stop(color: .pink, location: 0),
            Gradient.Stop(color: .orange, location: 0.24),
            Gradient.Stop(color: .yellow, location: 0.37),
            Gradient.Stop(color: .green, location: 0.5),
            Gradient.Stop(color: .cyan, location: 0.63),
            Gradient.Stop(color: .indigo, location: 0.78),
            Gradient.Stop(color: .purple, location: 1),
        ],
        // Goes from one side of the label to the other.
        startPoint: UnitPoint(x: 0, y: 0.07),
        endPoint: UnitPoint(x: 0.82, y: 0.32)
    )

    var body: some View {
        GradedCardShape()
            .fill(Self.rainbow)
            .opacity(0.3)
    }
}

private struct GradedCardLabel: View {
    let setCode: String
    let collectorNumber: String
    let finish: CardFinish
    let price: Decimal?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var fontSize: CGFloat = 11
    /// Fixed, so that cards next to each other line up even if one's text has to shrink.
    @ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 14

    var body: some View {
        // Shrinks both sides together, so a long price doesn't cut off the set.
        ViewThatFits(in: .horizontal) {
            ForEach([1, 0.9, 0.8, 0.7, 0.6], id: \.self) { scale in
                line(fontSize: fontSize * scale)
            }
        }
        .frame(height: height)
    }

    private func line(fontSize: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: "\(setCode.uppercased()) #\(collectorNumber)")
                .foregroundStyle(Color.secondary)
                .accessibilityLabel(setDescription)
            Spacer(minLength: 4)
            value
                .layoutPriority(1)
        }
        .font(.system(size: fontSize, weight: .bold, design: .rounded))
        // Section headers dim the primary and secondary styles.
        .foregroundStyle(Color.primary)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// Also says what the color of the glass means.
    private var setDescription: String {
        let set = "\(setCode.uppercased()) #\(collectorNumber)"
        return finish == .regular ? set : "\(set), \(String(localized: finish.name))"
    }

    @ViewBuilder
    private var value: some View {
        if let price {
            Text(price, format: .cardValue)
                // Rolls the digits up or down to the new price.
                .contentTransition(.numericText(value: NSDecimalNumber(decimal: price).doubleValue))
                .animation(reduceMotion ? nil : .snappy, value: price)
                .accessibilityLabel("Value: \(price, format: .currency(code: "USD"))")
        } else {
            Text(verbatim: "–")
                .foregroundStyle(Color.secondary)
                .accessibilityLabel("No price")
        }
    }
}

/// A circle with the number of copies, which widens if the number doesn't fit.
private struct QuantityBadge: View {
    let quantity: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 24

    var body: some View {
        Text(quantity, format: .number)
            .font(.system(.caption, design: .rounded, weight: .heavy))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(quantity)))
            .animation(reduceMotion ? nil : .snappy, value: quantity)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 5)
            .frame(minWidth: size, minHeight: size)
            .background(Color(uiColor: .systemGray4), in: .capsule)
            .accessibilityLabel("Quantity: \(quantity)")
    }
}
