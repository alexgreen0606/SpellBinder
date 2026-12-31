import CoreGraphics
import Foundation

/// The corners of a rectangle that's seen at an angle, in order around it.
nonisolated struct Quad: Equatable, Sendable {
    var corners: [CGPoint]

    var center: CGPoint {
        CGPoint(
            x: corners.map(\.x).reduce(0, +) / CGFloat(corners.count),
            y: corners.map(\.y).reduce(0, +) / CGFloat(corners.count)
        )
    }

    var area: CGFloat {
        abs(sides.map { $0.x * $1.y - $1.x * $0.y }.reduce(0, +)) / 2
    }

    var longestSide: CGFloat {
        sides.map { $0.distance(to: $1) }.max() ?? 0
    }

    private var sides: [(CGPoint, CGPoint)] {
        Array(zip(corners, corners.dropFirst() + corners.prefix(1)))
    }

    /// Whether this is something on the other card, like its art or the inside of its border. Anything much smaller
    /// than that can be a card on a page of a binder instead.
    func isPart(of card: Quad) -> Bool {
        card.contains(center) && area < card.area && area > card.area / 8
    }

    /// The rectangles that are whole cards, largest first. Leaves out parts of cards, and groups of cards next to each other,
    /// which can have the same proportions as a single one.
    static func cards(among quads: [Quad]) -> [Quad] {
        let quads = quads.sorted { $0.area > $1.area }
        var cards: [Quad] = []
        for (index, quad) in quads.enumerated()
        where !quad.isGroup(of: quads[(index + 1)...]) && !cards.contains(where: quad.isPart) {
            cards.append(quad)
        }
        return cards
    }

    /// Whether some of the others, from large to small, fill it without overlapping. The parts of a card leave more space.
    private func isGroup(of others: ArraySlice<Quad>) -> Bool {
        var members: [Quad] = []
        for other in others where other.area < area * 0.7 && contains(other.center) {
            if !members.contains(where: { $0.contains(other.center) || other.contains($0.center) }) {
                members.append(other)
            }
        }
        return members.count > 1 && members.map(\.area).reduce(0, +) > area * 0.75
    }

    /// Whether this can be the other card a moment later.
    func canFollow(_ card: Quad) -> Bool {
        center.distance(to: card.center) < card.longestSide / 2
            && (0.6...1.6).contains(area / card.area)
    }

    func contains(_ point: CGPoint) -> Bool {
        let path = CGMutablePath()
        path.addLines(between: corners)
        path.closeSubpath()
        return path.contains(point)
    }

    /// How far the corner that moved the most is from where it was.
    func distance(to other: Quad) -> CGFloat {
        zip(corners, other.corners).map { $0.distance(to: $1) }.max() ?? 0
    }

    /// The same shape, starting with the corner that's closest to the other's first one. Which corner is
    /// found first changes as a card turns.
    func aligned(to other: Quad) -> Quad {
        corners.indices
            .map(rotated)
            .min { $0.distance(to: other) < $1.distance(to: other) } ?? self
    }

    /// The same shape, starting with the corner that's this many further.
    func rotated(by count: Int) -> Quad {
        Quad(corners: Array(corners[count...] + corners[..<count]))
    }

    /// The same shape, starting with one of the short sides.
    var startingWithShortSide: Quad {
        let lengths = sides.map { $0.distance(to: $1) }
        return lengths[0] + lengths[2] > lengths[1] + lengths[3] ? rotated(by: 1) : self
    }

    func scaled(by scale: CGFloat) -> Quad {
        Quad(corners: corners.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
    }

    /// The same shape around the same middle, larger by a fraction of its size. Smaller if that's negative.
    func expanded(by fraction: CGFloat) -> Quad {
        let center = center
        return Quad(
            corners: corners.map { corner in
                CGPoint(
                    x: center.x + (corner.x - center.x) * (1 + fraction),
                    y: center.y + (corner.y - center.y) * (1 + fraction)
                )
            }
        )
    }

    func interpolated(to other: Quad, by fraction: CGFloat) -> Quad {
        Quad(
            corners: zip(corners, other.corners).map { start, end in
                CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            }
        )
    }
}

nonisolated private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}

/// Follows cards from one camera frame to the next, and notices when they stop moving.
nonisolated struct CardTracker {
    struct Card: Identifiable, Equatable, Sendable {
        let id: UUID
        var quad: Quad
        var isStable: Bool
    }

    private struct Track {
        var card: Card
        /// Where the card was found lately, oldest first.
        var sightings: [(time: TimeInterval, quad: Quad)]

        mutating func add(_ newQuad: Quad, at time: TimeInterval) {
            let quad = newQuad.aligned(to: card.quad)
            sightings.append((time, quad))
            // Keeps one from before the period, to know that the card has been in view for all of it.
            while sightings.count > 1, sightings[1].time <= time - stableDuration {
                sightings.removeFirst()
            }
            let tolerance = quad.longestSide * (card.isStable ? stableStillness : stillness)
            card.isStable = sightings[0].time <= time - stableDuration
                && sightings.allSatisfy { $0.quad.distance(to: quad) <= tolerance }
            card.quad = card.quad.interpolated(to: quad, by: smoothing)
        }
    }

    /// How long a card has to stay still before it's stable.
    private static let stableDuration: TimeInterval = 0.25
    /// How long to keep a card that's no longer found. Detection often misses a frame or two.
    private static let missingDuration: TimeInterval = 0.4
    /// How far the corners of a still card can move in that time, compared to its height. It only has to be slow enough for a
    /// clear picture.
    private static let stillness: CGFloat = 0.08
    /// The same for a card that's already stable, so that it doesn't flicker.
    private static let stableStillness: CGFloat = 0.16
    /// How much of each move to show right away. Smooths out the jitter of the detected corners.
    private static let smoothing: CGFloat = 0.5

    private var tracks: [Track] = []
    /// When the latest frame was taken.
    private var lastTime: TimeInterval?

    /// Takes the rectangles found in a frame, and returns every card that's in view.
    mutating func update(with quads: [Quad], at time: TimeInterval) -> [Card] {
        lastTime = time
        var unmatchedQuads = Quad.cards(among: quads)
        for index in tracks.indices {
            let quad = tracks[index].sightings.last?.quad ?? tracks[index].card.quad
            let closest = unmatchedQuads.indices
                .filter { unmatchedQuads[$0].canFollow(quad) }
                .min { unmatchedQuads[$0].center.distance(to: quad.center) < unmatchedQuads[$1].center.distance(to: quad.center) }
            guard let closest else { continue }
            tracks[index].add(unmatchedQuads.remove(at: closest), at: time)
        }
        tracks.removeAll { track in
            track.sightings.last.map { time - $0.time > Self.missingDuration } ?? true
        }
        // A card's outer edge is sometimes missed when its parts aren't.
        let newQuads = unmatchedQuads.filter { quad in
            !tracks.contains { quad.isPart(of: $0.card.quad) }
        }
        tracks += newQuads.map { quad in
            Track(card: Card(id: UUID(), quad: quad, isStable: false), sightings: [(time, quad)])
        }
        return tracks.map(\.card)
    }

    /// Exactly where a card is in the latest frame, or `nil` if it wasn't found in that.
    func sighting(of cardID: UUID) -> Quad? {
        guard let sighting = tracks.first(where: { $0.card.id == cardID })?.sightings.last,
              sighting.time == lastTime
        else { return nil }
        return sighting.quad
    }
}
