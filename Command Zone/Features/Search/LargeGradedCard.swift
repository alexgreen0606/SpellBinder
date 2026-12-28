import SwiftUI

/// A `GradedCard` that's shown large, with the full name of the card's set.
///
/// While it isn't zoomed, it has the same proportions and label as the small one, so it looks the same once
/// it's scaled down to that one's size. Animate `isZoomed` to change between them.
struct LargeGradedCard<Card: View>: View {
    let details: GradedCardDetails
    /// The width of the case.
    let width: CGFloat
    /// The width of the small card's case, or `nil` if there isn't one to look like.
    let smallWidth: CGFloat?
    let isZoomed: Bool
    /// Whether the case is made of glass, which blurs what's behind it, or invisible.
    var hasGlass = true
    /// Has to have the proportions of `CardShape`.
    @ViewBuilder let card: Card

    @ScaledMetric(relativeTo: .caption2) private var labelHeight = GradedCardMetrics.labelHeight

    /// How much larger everything around the card is than in the grid.
    private var scale: CGFloat {
        isZoomed ? LargeGradedCardMetrics.scale : smallScale
    }

    /// How much larger the whole case is than the small one.
    private var smallScale: CGFloat {
        smallWidth.map { width / $0 } ?? LargeGradedCardMetrics.scale
    }

    var body: some View {
        VStack(spacing: GradedCardMetrics.padding * scale) {
            label
                .frame(maxWidth: .infinity)
                .frame(height: labelHeight * scale)
            card
                .background {
                    EmptyCardSlot()
                }
                .accessibilitySortPriority(1)
        }
        .padding(GradedCardMetrics.padding * scale)
        .frame(width: width)
        .glassEffect(hasGlass ? .regular : .identity, in: GradedCardShape())
        .overlay(alignment: .bottomTrailing) {
            if details.quantity > 1 {
                QuantityBadge(quantity: details.quantity, scale: LargeGradedCardMetrics.scale)
                    .scaleEffect(scale / LargeGradedCardMetrics.scale, anchor: .bottomTrailing)
                    .offset(
                        x: GradedCardMetrics.badgeOverhang * scale,
                        y: GradedCardMetrics.badgeOverhang * scale
                    )
            }
        }
        .contentShape(GradedCardShape())
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        ZStack {
            GradedCardLabel(
                details: details,
                showsSetName: true,
                scale: LargeGradedCardMetrics.scale
            )
            .frame(width: labelWidth(in: width, scale: LargeGradedCardMetrics.scale))
            .modifier(LateFade(amount: isZoomed ? 1 : 0))
            .accessibilityHidden(!isZoomed)
            if let smallWidth {
                GradedCardLabel(details: details)
                    .frame(width: labelWidth(in: smallWidth, scale: 1))
                    .scaleEffect(smallScale)
                    .modifier(LateFade(amount: isZoomed ? 0 : 1))
                    .accessibilityHidden(true)
            }
        }
    }

    private func labelWidth(in width: CGFloat, scale: CGFloat) -> CGFloat {
        max(0, width - 2 * (GradedCardMetrics.padding + GradedCardMetrics.labelInset) * scale)
    }
}

/// Fades a view in during the second half of an animation, or out during the first half. Views that replace
/// each other are never visible at the same time.
private struct LateFade: ViewModifier, Animatable {
    var amount: CGFloat

    nonisolated var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(min(max(2 * amount - 1, 0), 1))
    }
}

nonisolated enum LargeGradedCardMetrics {
    /// How much larger the label, the badge, and the space around the card are than in the grid.
    static let scale: CGFloat = 2

    /// How wide the case can be without being taller than `height`.
    static func maxWidth(forHeight height: CGFloat) -> CGFloat {
        let padding = GradedCardMetrics.padding * scale
        // Leaves room for larger text.
        let labelHeight = GradedCardMetrics.labelHeight * scale * 1.4
        return (height - labelHeight - 3 * padding) * CardShape.aspectRatio + 2 * padding
    }
}
