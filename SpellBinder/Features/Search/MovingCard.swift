import SwiftUI

/// A card on its way between two places, which can have a case in one of them and not in the other.
struct MovingCard<Card: View>: View {
    let details: GradedCardDetails
    /// Animate this along with `frame` to make the case appear or disappear.
    let isInCase: Bool
    /// The case's frame. Use `frame(around:)` if there isn't one.
    let frame: CGRect
    /// How far it's turned around the middle of `frame`.
    var angle = Angle.zero
    /// Has to have the proportions of `CardShape`.
    @ViewBuilder let card: Card

    /// The frame that puts a card without a case at `cardFrame`. Only as tall as the card needs, so the invisible label sticks
    /// out at the top.
    static func frame(around cardFrame: CGRect) -> CGRect {
        cardFrame.insetBy(dx: -GradedCardMetrics.padding, dy: -GradedCardMetrics.padding)
    }

    var body: some View {
        GradedCard(details: details) {
            EmptyCardSlot()
                .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        }
        .opacity(isInCase ? 1 : 0)
        // Not in the case, because the card stays visible while that fades.
        .overlay(alignment: .bottom) {
            card
                .padding(GradedCardMetrics.padding)
        }
        .modifier(MovingFrame(frame: frame, angle: angle))
    }
}

/// Lines a case up with the bottom of a frame that can animate. Lays it out again at every step, so that its label stays
/// sharp.
private struct MovingFrame: ViewModifier, Animatable {
    var frame: CGRect
    var angle: Angle

    nonisolated var animatableData: AnimatablePair<CGRect.AnimatableData, Angle.AnimatableData> {
        get { AnimatablePair(frame.animatableData, angle.animatableData) }
        set {
            frame.animatableData = newValue.first
            angle.animatableData = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: max(0, frame.width))
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: max(0, frame.height), alignment: .bottom)
            .rotationEffect(angle)
            .position(x: frame.midX, y: frame.midY)
    }
}
