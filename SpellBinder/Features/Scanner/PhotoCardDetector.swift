import CoreGraphics

/// Finds every card in a photo. Takes longer than `CardDetector`, but also finds small ones and ones that are hard to see.
nonisolated struct PhotoCardDetector {
    /// Large enough to find the edges of small cards.
    private static let maxSize: CGFloat = 2000
    /// How many tiles to look at along each side. They overlap by half, so that every card is completely in one of them.
    private static let tileCounts = [1, 3, 5]

    private let detector = CardDetector()

    /// In pixels from the top left, in rows from top to bottom.
    func quads(in photo: CGImage) -> [Quad] {
        let scale = min(1, Self.maxSize / CGFloat(max(photo.width, photo.height)))
        guard let image = scale < 1 ? photo.scaled(by: scale) : photo else { return [] }
        let quads = Self.cards(among: Self.tileCounts.flatMap { quads(in: image, tileCount: $0) })
        // Otherwise the only thing to find is the card's art, or nothing at all.
        if let wholeCard = Self.wholeCard(photo), quads.count < 2,
           quads.allSatisfy({ $0.scaled(by: 1 / scale).area < wholeCard.area * 0.6 }) {
            return [wholeCard]
        }
        return Self.inRows(quads).map { $0.scaled(by: 1 / scale) }
    }

    private func quads(in image: CGImage, tileCount: Int) -> [Quad] {
        let size = CGSize(
            width: CGFloat(image.width) * 2 / CGFloat(tileCount + 1),
            height: CGFloat(image.height) * 2 / CGFloat(tileCount + 1)
        )
        return (0..<tileCount * tileCount).flatMap { index -> [Quad] in
            let frame = CGRect(
                x: CGFloat(index % tileCount) * size.width / 2,
                y: CGFloat(index / tileCount) * size.height / 2,
                width: size.width,
                height: size.height
            ).integral
            guard let tile = image.cropping(to: frame) else { return [] }
            // The ones at the edge are cut off.
            let interior = CGRect(x: 0, y: 0, width: tile.width, height: tile.height).insetBy(dx: 4, dy: 4)
            return detector.quads(in: tile)
                .filter { $0.corners.allSatisfy(interior.contains) }
                .map { quad in
                    Quad(corners: quad.corners.map { CGPoint(x: $0.x + frame.minX, y: $0.y + frame.minY) })
                }
        }
    }

    /// Cards in a photo are usually about equally large, unlike parts of them or shapes between them. So the ones with a
    /// size that's common go first, and leave no room for any others in the same place.
    private static func cards(among quads: [Quad]) -> [Quad] {
        var distinctQuads: [Quad] = []
        for quad in quads.sorted(by: { $0.area > $1.area })
        where !distinctQuads.contains(where: { quad.isAlmostSame(as: $0) }) {
            distinctQuads.append(quad)
        }
        let areas = distinctQuads.map(\.area)
        let scoredQuads = distinctQuads.map { quad in
            (quad: quad, score: CGFloat(areas.count { (0.75...1.33).contains($0 / quad.area) }) * quad.area)
        }.sorted { $0.score > $1.score }

        guard let usualArea = scoredQuads.first?.quad.area else { return [] }
        var cards: [Quad] = []
        for (quad, _) in scoredQuads
        where (0.35...2.8).contains(quad.area / usualArea)
            && !cards.contains(where: { $0.contains(quad.center) || quad.contains($0.center) }) {
            cards.append(quad)
        }
        return cards
    }

    /// The whole photo, if it could be of just a card without anything around it, like a scan.
    private static func wholeCard(_ photo: CGImage) -> Quad? {
        let size = CGSize(width: photo.width, height: photo.height)
        let aspectRatio = min(size.width, size.height) / max(size.width, size.height)
        guard abs(aspectRatio - CardShape.aspectRatio) < 0.03 else { return nil }
        return Quad(
            corners: [
                .zero,
                CGPoint(x: size.width, y: 0),
                CGPoint(x: size.width, y: size.height),
                CGPoint(x: 0, y: size.height),
            ]
        )
    }

    private static func inRows(_ quads: [Quad]) -> [Quad] {
        var rows: [[Quad]] = []
        for quad in quads.sorted(by: { $0.center.y < $1.center.y }) {
            if let first = rows.last?.first, quad.center.y - first.center.y < first.longestSide / 2 {
                rows[rows.count - 1].append(quad)
            } else {
                rows.append([quad])
            }
        }
        return rows.flatMap { row in row.sorted { $0.center.x < $1.center.x } }
    }
}

nonisolated private extension Quad {
    /// Whether it's the same rectangle, or the inside of a border around it.
    func isAlmostSame(as other: Quad) -> Bool {
        hypot(center.x - other.center.x, center.y - other.center.y) < longestSide * 0.06 && area > other.area * 0.8
    }
}

nonisolated private extension CGImage {
    func scaled(by scale: CGFloat) -> CGImage? {
        let size = CGSize(width: (CGFloat(width) * scale).rounded(), height: (CGFloat(height) * scale).rounded())
        let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        context?.interpolationQuality = .high
        context?.draw(self, in: CGRect(origin: .zero, size: size))
        return context?.makeImage()
    }
}
