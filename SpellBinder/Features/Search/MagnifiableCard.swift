import SwiftUI

/// Makes a card larger while the user pinches, and moves it along with their fingers. It goes back to its place once they
/// let go.
@Observable
final class CardMagnifier {
    private static let maxScale: CGFloat = 4

    /// Whether the user is pinching.
    private(set) var isActive = false
    fileprivate private(set) var scale: CGFloat = 1
    /// How far the fingers have moved since the start.
    fileprivate private(set) var offset = CGSize.zero
    /// The point of the card that was between the fingers at the start, and stays there. Can be outside of the card. Kept
    /// afterwards, so that the card shrinks back toward the same point.
    fileprivate private(set) var anchor = UnitPoint.center
    /// Where the card is while it isn't magnified, in global coordinates.
    @ObservationIgnored fileprivate var cardFrame = CGRect.zero

    /// `location` is the point between the fingers, in global coordinates.
    fileprivate func start(at location: CGPoint) {
        guard !cardFrame.isEmpty else { return }
        anchor = UnitPoint(
            x: (location.x - cardFrame.minX) / cardFrame.width,
            y: (location.y - cardFrame.minY) / cardFrame.height
        )
        offset = .zero
        withAnimation(.easeOut(duration: 0.2)) {
            isActive = true
        }
    }

    fileprivate func update(scale: CGFloat, movedBy distance: CGSize) {
        guard isActive else { return }
        self.scale = min(max(scale, 1), Self.maxScale)
        offset.width += distance.width
        offset.height += distance.height
    }

    fileprivate func end() {
        guard isActive else { return }
        withAnimation(.spring(duration: 0.35, bounce: 0.1)) {
            scale = 1
            offset = .zero
        }
        withAnimation(.easeOut(duration: 0.2)) {
            isActive = false
        }
    }
}

extension View {
    /// Makes this the card that `magnifier` magnifies.
    func magnified(by magnifier: CardMagnifier) -> some View {
        modifier(MagnifiedCard(magnifier: magnifier))
    }

    /// Lets the user pinch anywhere in this view to use `magnifier`.
    func magnifyGesture(_ magnifier: CardMagnifier, isEnabled: Bool) -> some View {
        gesture(CardPinchGesture(magnifier: magnifier, isEnabled: isEnabled))
    }
}

/// The only view that updates while the fingers move.
private struct MagnifiedCard: ViewModifier {
    let magnifier: CardMagnifier

    func body(content: Content) -> some View {
        content
            .scaleEffect(magnifier.scale, anchor: magnifier.anchor)
            .offset(magnifier.offset)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                magnifier.cardFrame = frame
            }
    }
}

/// Unlike `MagnifyGesture`, this knows where the fingers move.
private struct CardPinchGesture: UIGestureRecognizerRepresentable {
    let magnifier: CardMagnifier
    let isEnabled: Bool

    final class Coordinator {
        /// The point between the fingers, in global coordinates.
        var location = CGPoint.zero
        var touchCount = 0
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        let location = context.converter.location(in: .global)
        switch recognizer.state {
        case .began:
            magnifier.start(at: location)
            magnifier.update(scale: recognizer.scale, movedBy: .zero)
        case .changed:
            // The point between the fingers jumps when one of them lifts, but the card shouldn't.
            let isSameTouches = recognizer.numberOfTouches == coordinator.touchCount
            magnifier.update(
                scale: recognizer.scale,
                movedBy: isSameTouches
                    ? CGSize(
                        width: location.x - coordinator.location.x,
                        height: location.y - coordinator.location.y
                    )
                    : .zero
            )
        case .ended, .cancelled, .failed:
            magnifier.end()
        default:
            break
        }
        coordinator.location = location
        coordinator.touchCount = recognizer.numberOfTouches
    }
}
