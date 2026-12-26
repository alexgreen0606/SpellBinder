import SwiftUI

/// A card inside a glass case with a label above it, like a professionally graded one. The label has the
/// card's set, treatment, value, and language unless it's English. If there are several copies, a badge
/// hangs over the corner.
///
/// While the card can be selected, the case is taller to fit a toggle at the top.
struct GradedCard<Card: View>: View {
    let details: GradedCardDetails
    /// `nil` while the card can't be selected.
    var isSelected: Bool?
    /// Called with the size of the badge whenever it changes, for `BadgedGradedCardShape`.
    var onBadgeResize: (CGSize) -> Void = { _ in }
    /// Has to have the proportions of `CardShape`.
    @ViewBuilder let card: Card

    var body: some View {
        VStack(spacing: GradedCardMetrics.padding) {
            if let isSelected {
                SelectionToggle(isSelected: isSelected)
                    .transition(.opacity)
            }
            GradedCardLabel(details: details)
                .padding(.horizontal, GradedCardMetrics.labelInset)
                // Any larger, and the label wouldn't fit above the card.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            card
                .background {
                    EmptyCardSlot()
                }
                .accessibilitySortPriority(1)
        }
        .padding(GradedCardMetrics.padding)
        // The same color as a list's selected rows.
        .glassEffect(
            .regular.tint(isSelected == true ? Color(uiColor: .systemGray4) : nil),
            in: GradedCardShape()
        )
        .overlay(alignment: .bottomTrailing) {
            if details.quantity > 1 {
                QuantityBadge(quantity: details.quantity)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .onGeometryChange(for: CGSize.self, of: \.size, action: onBadgeResize)
                    .offset(x: GradedCardMetrics.badgeOverhang, y: GradedCardMetrics.badgeOverhang)
            }
        }
        .animation(.smooth(duration: 0.25), value: isSelected)
        .contentShape(GradedCardShape())
        .accessibilityElement(children: .combine)
    }
}

nonisolated enum GradedCardMetrics {
    /// The space around the card, and between it and the label.
    static let padding: CGFloat = 6
    /// The extra space on both sides of the label.
    static let labelInset: CGFloat = 2
    static let labelHeight: CGFloat = 23
    /// How far the badge hangs over the corner.
    static let badgeOverhang: CGFloat = 6
}

/// The outline of a graded card's case, with corners that scale with its size.
nonisolated struct GradedCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        // PSA's cases are 80 mm wide. Their corners have a radius of about 2.4 mm, measured from scans.
        Path(roundedRect: rect, cornerRadius: rect.width * 2.4 / 80, style: .circular)
    }
}

/// The outline of a graded card's case together with its badge.
nonisolated struct BadgedGradedCardShape: Shape {
    /// `nil` if there's no badge.
    let badgeSize: CGSize?

    func path(in rect: CGRect) -> Path {
        let casePath = GradedCardShape().path(in: rect)
        guard let badgeSize else { return casePath }
        let badgeFrame = CGRect(
            x: rect.maxX + GradedCardMetrics.badgeOverhang - badgeSize.width,
            y: rect.maxY + GradedCardMetrics.badgeOverhang - badgeSize.height,
            width: badgeSize.width,
            height: badgeSize.height
        )
        return casePath.union(Path(roundedRect: badgeFrame, cornerRadius: badgeSize.height / 2))
    }
}

/// The molded edge that holds the card inside its case. The card covers it, so it only shows while the case
/// is empty, like when the image is still loading.
struct EmptyCardSlot: View {
    var body: some View {
        ZStack {
            // Light caught by the inside of the edge.
            CardShape()
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.08), .white.opacity(0.02), .white.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 3
                )
            // The edge itself, which is brightest in opposite corners, like the rim of real glass.
            CardShape()
                .stroke(
                    LinearGradient(
                        colors: [
                            .primary.opacity(0.35),
                            .primary.opacity(0.1),
                            .primary.opacity(0.1),
                            .primary.opacity(0.25),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
        }
        // Only leaves the inner half of the lines, so they never stick out from behind the card.
        .clipShape(CardShape())
        .accessibilityHidden(true)
    }
}

struct GradedCardLabel: View {
    let details: GradedCardDetails
    /// Whether to show the set's full name instead of its code.
    var showsSetName = false
    /// How much larger it is than in a grid.
    var scale: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var fontSize: CGFloat = 11
    @ScaledMetric(relativeTo: .caption2) private var treatmentFontSize: CGFloat = 9.5
    /// Fixed, so that cards next to each other line up even if one's text has to shrink.
    @ScaledMetric(relativeTo: .caption2) private var height = GradedCardMetrics.labelHeight

    var body: some View {
        // The lines overlap a little, but only where neither has any text.
        VStack(alignment: .leading, spacing: -1.5 * scale) {
            // Shrinks both sides together, so a long price doesn't cut off the set.
            ViewThatFits(in: .horizontal) {
                ForEach([1, 0.9, 0.8, 0.7, 0.6], id: \.self) { shrinkage in
                    setAndValue(fontSize: fontSize * scale * shrinkage)
                }
                if showsSetName {
                    wrappedSetAndValue
                }
            }
            treatmentAndLanguage
        }
        // Otherwise the text would shrink to fit the height too.
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: height * scale)
        .animation(reduceMotion ? nil : .smooth, value: details.treatment)
        .animation(reduceMotion ? nil : .smooth, value: details.language)
    }

    private var treatmentAndLanguage: some View {
        HStack(spacing: 0) {
            Text(details.treatment)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4 * scale)
            if let language = details.language, language != .english {
                Text(verbatim: language.printedCode)
                    .layoutPriority(1)
                    .accessibilityLabel(language.name)
            }
        }
        .font(.system(size: treatmentFontSize * scale, weight: .semibold, design: .rounded))
        // Section headers dim the secondary style.
        .foregroundStyle(Color.secondary)
        .lineLimit(1)
        .contentTransition(.opacity)
    }

    private var printing: Text {
        let set = showsSetName ? details.setName : details.setCode.uppercased()
        return Text(verbatim: "\(set) #\(details.collectorNumber)")
    }

    /// For a set's name that's too long for one line.
    private var wrappedSetAndValue: some View {
        HStack(spacing: 0) {
            printing
                .font(.system(size: fontSize * scale * 0.52, weight: .bold, design: .rounded))
                .foregroundStyle(Color.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4 * scale)
            value
                .font(.system(size: fontSize * scale, weight: .bold, design: .rounded))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .monospacedDigit()
    }

    private func setAndValue(fontSize: CGFloat) -> some View {
        HStack(spacing: 0) {
            printing
                .foregroundStyle(Color.secondary)
            Spacer(minLength: 4 * scale)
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

    @ViewBuilder
    private var value: some View {
        if let price = details.price {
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
struct QuantityBadge: View {
    let quantity: Int
    /// How much larger it is than in a grid.
    var scale: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 24
    @ScaledMetric(relativeTo: .caption) private var fontSize: CGFloat = 12

    var body: some View {
        Text(quantity, format: .number)
            .font(.system(size: fontSize * scale, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(quantity)))
            .animation(reduceMotion ? nil : .snappy, value: quantity)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 5 * scale)
            .frame(minWidth: size * scale, minHeight: size * scale)
            .background(Color(uiColor: .systemGray4), in: .capsule)
            .accessibilityLabel("Quantity: \(quantity)")
    }
}

/// Looks and animates like the toggle that a list's rows have while they can be selected.
private struct SelectionToggle: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .resizable()
            .foregroundStyle(isSelected ? Color.white : Color(uiColor: .tertiaryLabel), Color.accentColor)
            // Draws the checkmark, but only fades it out.
            .contentTransition(isSelected ? .symbolEffect(.replace) : .opacity)
            .frame(width: 22, height: 22)
            // The card has the selected trait instead.
            .accessibilityHidden(true)
    }
}
