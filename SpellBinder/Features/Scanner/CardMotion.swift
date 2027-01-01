import SwiftUI

/// Where the shapes over the cards are right now. They glide after the cards that the camera finds, because those jump around a
/// little from frame to frame.
@Observable
final class CardMotion {
    /// In the coordinates of the preview.
    private(set) var quads: [UUID: Quad] = [:]
    @ObservationIgnored private var springs: [UUID: QuadSpring] = [:]
    /// Where the cards were found last.
    @ObservationIgnored var targets: [UUID: Quad] = [:]

    var isIdle: Bool { targets.isEmpty && springs.isEmpty }

    /// Call this for every frame on screen. New shapes start right where their card is.
    func advance(by duration: TimeInterval) {
        springs = targets.reduce(into: [:]) { newSprings, target in
            var spring = springs[target.key] ?? QuadSpring(quad: target.value)
            spring.move(toward: target.value, for: duration)
            newSprings[target.key] = spring
        }
        let newQuads = springs.mapValues(\.quad)
        if newQuads != quads {
            quads = newQuads
        }
    }
}

/// Moves the corners of a shape toward another one without overshooting.
nonisolated struct QuadSpring {
    /// How fast it reacts. Slow while the card hardly moves, which is mostly from finding its corners a bit differently each time.
    /// Fast while it really moves, so that the shape doesn't fall behind.
    private static let stiffness: ClosedRange<CGFloat> = 6...45
    /// How far it can be from the card for each of those, compared to the card's height.
    private static let distances: ClosedRange<CGFloat> = 0.01...0.08

    private(set) var quad: Quad
    private var velocities: [CGVector]

    init(quad: Quad) {
        self.quad = quad
        velocities = quad.corners.map { _ in .zero }
    }

    mutating func move(toward target: Quad, for duration: TimeInterval) {
        // Which corner is found first can change.
        let target = target.aligned(to: quad)
        let distance = quad.distance(to: target) / max(target.longestSide, 1)
        let progress = (distance - Self.distances.lowerBound) / (Self.distances.upperBound - Self.distances.lowerBound)
        let stiffness = Self.stiffness.lowerBound
            + (Self.stiffness.upperBound - Self.stiffness.lowerBound) * min(max(progress, 0), 1)
        for index in quad.corners.indices {
            let end = target.corners[index]
            let x = Self.moved(quad.corners[index].x - end.x, velocities[index].dx, stiffness: stiffness, for: duration)
            let y = Self.moved(quad.corners[index].y - end.y, velocities[index].dy, stiffness: stiffness, for: duration)
            quad.corners[index] = CGPoint(x: end.x + x.offset, y: end.y + y.offset)
            velocities[index] = CGVector(dx: x.velocity, dy: y.velocity)
        }
    }

    /// The exact motion of a critically damped spring, so that it's the same at any frame rate.
    private static func moved(
        _ offset: CGFloat,
        _ velocity: CGFloat,
        stiffness: CGFloat,
        for duration: TimeInterval
    ) -> (offset: CGFloat, velocity: CGFloat) {
        let change = (velocity + stiffness * offset) * duration
        let decay = exp(-stiffness * duration)
        return ((offset + change) * decay, (velocity - stiffness * change) * decay)
    }
}
