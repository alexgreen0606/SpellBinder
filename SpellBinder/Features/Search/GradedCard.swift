import SwiftUI

/// A card inside a case with a label above it, like a professionally graded one. The label has the card's set, and a
/// copy's language unless it's English. Below that is what a copy is worth, or a variant in each of its finishes. If there
/// are several copies, a badge hangs over the corner.
///
/// The case only looks like glass. There can be many of these on screen, and real glass makes them scroll slowly. Only
/// `LargeGradedCard` has that.
///
/// While the card can be selected, there's a mark in its corner. The badge has the opposite one.
struct GradedCard<Card: View>: View {
    let details: GradedCardDetails
    /// `nil` while the card can't be selected.
    var isSelected: Bool?
    /// Whether something else on top of the card already shows that it's selected.
    var hidesSelectionMark = false
    /// Called with the size of the badge whenever it changes, for `BadgedGradedCardShape`.
    var onBadgeResize: (CGSize) -> Void = { _ in }
    /// Has to have the proportions of `CardShape`. Leave an `EmptyCardSlot` wherever there's no image.
    @ViewBuilder let card: Card

    var body: some View {
        VStack(spacing: GradedCardMetrics.padding) {
            GradedCardLabel(details: details)
                .padding(.horizontal, GradedCardMetrics.labelInset)
                // Any larger, and the label wouldn't fit above the card.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            card
                .overlay(alignment: .bottomLeading) {
                    if let isSelected, !hidesSelectionMark {
                        CardSelectionMark(isSelected: isSelected)
                            .padding(6)
                            .transition(.opacity)
                    }
                }
                .accessibilitySortPriority(1)
        }
        .padding(GradedCardMetrics.padding)
        .foilTint(details.caseFinish)
        .background {
            GradedCardCase(isSelected: isSelected == true)
        }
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
    /// The height of a label with that many prices, one below the other.
    static func labelHeight(lineCount: Int) -> CGFloat {
        labelHeight + CGFloat(lineCount - 1) * priceLineHeight
    }

    fileprivate static let labelHeight: CGFloat = 24
    fileprivate static let priceLineHeight: CGFloat = 11
    /// How far the badge hangs over the corner.
    static let badgeOverhang: CGFloat = 6

    static func caseHeight(forWidth width: CGFloat, labelHeight: CGFloat) -> CGFloat {
        max(0, width - 2 * padding) / CardShape.aspectRatio + labelHeight + 3 * padding
    }
}

/// The height of a small `GradedCardLabel`, which grows with the size of the user's text.
///
/// Stops growing where the label does, so that views around the label get the same height as the label itself.
struct GradedCardLabelHeight: DynamicProperty {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func callAsFunction(lineCount: Int) -> CGFloat {
        scaled(GradedCardMetrics.labelHeight) + CGFloat(lineCount - 1) * scaled(GradedCardMetrics.priceLineHeight)
    }

    private func scaled(_ height: CGFloat) -> CGFloat {
        // The default size, which is quicker without the metrics.
        guard dynamicTypeSize != .large else { return height }
        let category = UIContentSizeCategory(min(dynamicTypeSize, .xxLarge))
        return UIFontMetrics(forTextStyle: .caption2).scaledValue(
            for: height,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: category)
        )
    }
}

/// Stands in for glass, with light on its edge.
struct GradedCardCase: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            GradedCardShape()
                // The same color as a list's selected rows.
                .fill(isSelected ? Color(uiColor: .systemGray4) : Color(.cardCase))
            GradedCardShape()
                .stroke(
                    LinearGradient(
                        colors: [.primary.opacity(0.24), .primary.opacity(0.08), .primary.opacity(0.18)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        }
        .accessibilityHidden(true)
    }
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

/// The set and language of a card, and below that, a line for each price with the finish that it's for.
struct GradedCardLabel: View {
    let details: GradedCardDetails
    /// Whether to show the set's full name instead of its code.
    var showsSetName = false
    /// How much larger it is than in a grid.
    var scale: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var fontSize: CGFloat = 11
    @ScaledMetric(relativeTo: .caption2) private var priceFontSize: CGFloat = 10.5
    @ScaledMetric(relativeTo: .caption2) private var finishFontSize: CGFloat = 9.5
    /// Fixed, so that cards next to each other line up even if one's text has to shrink.
    private var height = GradedCardLabelHeight()

    init(details: GradedCardDetails, showsSetName: Bool = false, scale: CGFloat = 1) {
        self.details = details
        self.showsSetName = showsSetName
        self.scale = scale
    }

    var body: some View {
        // The lines overlap a little, but only where neither has any text.
        VStack(alignment: .leading, spacing: -1.5 * scale) {
            if showsSetName {
                // Only for the large card. Trying both takes too long for every card in a grid.
                ViewThatFits(in: .horizontal) {
                    // Takes as little space as it can, but then shrinks only as far as it has to.
                    printingAndLanguage(fontSize: fontSize * scale * Self.minimumScale)
                        .hidden()
                        .frame(maxWidth: .infinity, minHeight: fontSize * scale * 1.2)
                        .overlay {
                            printingAndLanguage(fontSize: fontSize * scale)
                        }
                    // For a set's name that's too long for one line.
                    printingAndLanguage(fontSize: fontSize * scale * 0.52, lineLimit: 2)
                }
            } else {
                printingAndLanguage(fontSize: fontSize * scale)
            }
            ForEach(Array(details.prices.enumerated()), id: \.offset) { _, price in
                finishAndPrice(price)
                    // It doesn't move along while it disappears, so it would end up on top of the card.
                    .transition(.opacity.animation(.easeOut(duration: 0.1)))
            }
        }
        .monospacedDigit()
        // Otherwise the text would shrink to fit the height too.
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: height(lineCount: details.labelLineCount) * scale, alignment: .top)
        .animation(reduceMotion ? nil : .smooth, value: details.prices.map(\.finish))
        .animation(reduceMotion ? nil : .smooth, value: details.language)
    }

    /// How much the set can shrink to fit.
    private static let minimumScale: CGFloat = 0.6

    private func printingAndLanguage(fontSize: CGFloat, lineLimit: Int = 1) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            printing
                .lineLimit(lineLimit)
                .minimumScaleFactor(Self.minimumScale)
            let language = details.language.flatMap { $0 == .english ? nil : $0 }
            Spacer(minLength: language == nil ? 0 : 4 * scale)
            if let language {
                Text(verbatim: language.printedCode)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .layoutPriority(1)
                    .accessibilityLabel(language.name)
            }
        }
        .font(.system(size: fontSize, weight: .bold, design: .rounded))
        // Section headers dim the primary and secondary styles.
        .foregroundStyle(Color.secondary)
    }

    private var printing: Text {
        Text(verbatim: "\(showsSetName ? details.setName : details.setCode.uppercased()) #\(details.collectorNumber)")
    }

    /// Only has the price for a copy in the regular finish.
    private func finishAndPrice(_ finishPrice: GradedCardDetails.FinishPrice) -> some View {
        let price = finishPrice.price
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            if let finish = finishPrice.finish {
                Text(finish)
                    .font(.system(size: finishFontSize * scale, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.secondary)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 4 * scale)
            CardPriceText(price: price)
                .font(.system(size: priceFontSize * scale, weight: .bold, design: .rounded))
                // Rolls the digits up or down to the new price.
                .contentTransition(.numericText(value: NSDecimalNumber(decimal: price ?? 0).doubleValue))
                .animation(reduceMotion ? nil : .snappy, value: price)
                .foregroundStyle(price == nil ? Color.secondary : Color.primary)
                .layoutPriority(1)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// What a card is worth, or a dash if nobody knows.
private struct CardPriceText: View {
    let price: Decimal?

    var body: some View {
        if let price {
            Text(price, format: .cardValue)
                .accessibilityLabel("Value: \(price, format: .currency(code: "USD"))")
        } else {
            Text(verbatim: "–")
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

/// A checkmark, or an empty circle to put it in. Stays visible on top of any artwork.
private struct CardSelectionMark: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .resizable()
            .fontWeight(.medium)
            .foregroundStyle(.white, Color.accentColor)
            // Draws the checkmark, but only fades it out.
            .contentTransition(isSelected ? .symbolEffect(.replace) : .opacity)
            .background {
                Circle()
                    .fill(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.35)))
                    .padding(isSelected ? -1.5 : 0)
            }
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.3), radius: 2)
            // The card has the selected trait instead.
            .accessibilityHidden(true)
    }
}
