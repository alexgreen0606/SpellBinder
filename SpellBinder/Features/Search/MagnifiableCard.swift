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
    /// The card that the user last pinched. Kept afterwards for the same reason.
    fileprivate private(set) var cardID: UUID?
    /// Where the cards are while they aren't magnified, in global coordinates, by their ID.
    @ObservationIgnored fileprivate var cardFrames: [UUID: CGRect] = [:]

    /// `location` is the point between the fingers, in global coordinates.
    fileprivate func start(_ cardID: UUID, at location: CGPoint) {
        guard let cardFrame = cardFrames[cardID], !cardFrame.isEmpty else { return }
        self.cardID = cardID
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
    /// Makes this a card that `magnifier` can magnify.
    func magnified(by magnifier: CardMagnifier, cardID: UUID) -> some View {
        modifier(MagnifiedCard(magnifier: magnifier, cardID: cardID))
    }

    /// Lets the user pinch anywhere in this view to magnify the card with `cardID`, which is only called once they start.
    func magnifyGesture(_ magnifier: CardMagnifier, cardID: @escaping () -> UUID, isEnabled: Bool) -> some View {
        gesture(CardPinchGesture(magnifier: magnifier, cardID: cardID, isEnabled: isEnabled))
    }
}

/// The only view that updates while the fingers move.
private struct MagnifiedCard: ViewModifier {
    let magnifier: CardMagnifier
    let cardID: UUID

    func body(content: Content) -> some View {
        let isMagnified = magnifier.cardID == cardID
        content
            .scaleEffect(isMagnified ? magnifier.scale : 1, anchor: isMagnified ? magnifier.anchor : .center)
            .offset(isMagnified ? magnifier.offset : .zero)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                magnifier.cardFrames[cardID] = frame
            }
            .onDisappear {
                magnifier.cardFrames[cardID] = nil
            }
    }
}

/// Unlike `MagnifyGesture`, this knows where the fingers move, and a scroll view never takes them over.
private struct CardPinchGesture: UIGestureRecognizerRepresentable {
    let magnifier: CardMagnifier
    let cardID: () -> UUID
    let isEnabled: Bool

    final class Coordinator {
        /// The point between the fingers, in global coordinates.
        var location = CGPoint.zero
        var touchCount = 0
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> CardPinchRecognizer {
        let recognizer = CardPinchRecognizer()
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: CardPinchRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: CardPinchRecognizer, context: Context) {
        let coordinator = context.coordinator
        let location = context.converter.location(in: .global)
        switch recognizer.state {
        case .began:
            magnifier.start(cardID(), at: location)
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

/// Begins as soon as there are two fingers, instead of when they move apart. Otherwise, if they also move sideways, a scroll view
/// would start to scroll first. Once it has, this doesn't begin anymore.
///
/// Keeps going until both fingers lift.
private final class CardPinchRecognizer: UIGestureRecognizer {
    /// How much further apart the fingers are than at the start.
    private(set) var scale: CGFloat = 1
    /// At most two.
    private var fingers: [UITouch] = []
    /// How far apart the fingers were when `scale` was 1.
    private var initialDistance: CGFloat = 1

    private var isPinching: Bool { state == .began || state == .changed }

    private var distance: CGFloat {
        let locations = fingers.map { $0.location(in: nil) }
        return max(1, hypot(locations[0].x - locations[1].x, locations[0].y - locations[1].y))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if fingers.count < 2 {
                fingers.append(touch)
            } else {
                ignore(touch, for: event)
            }
        }
        guard fingers.count == 2 else { return }
        // Doesn't jump if one of them was lifted in between.
        initialDistance = distance / scale
        if state == .possible {
            state = .began
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isPinching else { return }
        if fingers.count == 2 {
            scale = distance / initialDistance
        }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.removeAll(where: touches.contains)
        if fingers.isEmpty {
            state = isPinching ? .ended : .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.removeAll(where: touches.contains)
        if fingers.isEmpty {
            state = isPinching ? .cancelled : .failed
        }
    }

    override func reset() {
        scale = 1
        fingers = []
    }
}
