import CoreGraphics
import Foundation
import ImageIO

/// Tells printings apart by what they look like: their art, frame, and border.
nonisolated enum CardPictureComparison {
    /// Small enough that reflections and slightly wrong corners hardly matter.
    private static let width = 24
    private static let height = 34
    /// How alike two pictures have to be for the same card.
    private static let sameCardSimilarity = 0.8
    /// How alike their art has to be too. Many cards have the same frame, so the pictures alone can be alike by accident.
    private static let sameArtSimilarity = 0.6
    /// Where the art is on most cards, from 0 to 1.
    private static let artFrame = CGRect(x: 0.08, y: 0.12, width: 0.84, height: 0.42)

    /// The printing that looks the most like the picture. `nil` if no images load.
    static func closest(
        to picture: CGImage,
        in printings: [ScryfallClient.CardResult]
    ) async -> ScryfallClient.CardResult? {
        guard let picturePixels = pixels(of: picture) else { return nil }
        let scores = await withTaskGroup { group in
            for (index, printing) in printings.enumerated() {
                guard let url = printing.images?.small else { continue }
                group.addTask {
                    (index, await image(at: url).flatMap(pixels).map { similarity(of: $0, to: picturePixels) })
                }
            }
            return await group.reduce(into: [Int: Double]()) { scores, result in
                scores[result.0] = result.1
            }
        }
        return scores.max { $0.value < $1.value }.map { printings[$0.key] }
    }

    /// Whether two pictures show the same card, even if one is upside down.
    static func isSameCard(_ first: CGImage, _ second: CGImage) -> Bool {
        [second, second.turnedAround()].contains { second in
            similarity(of: first, to: second) > sameCardSimilarity
                && similarity(of: art(of: first), to: art(of: second)) > sameArtSimilarity
        }
    }

    private static func art(of card: CGImage) -> CGImage {
        let size = CGSize(width: card.width, height: card.height)
        let frame = artFrame.applying(CGAffineTransform(scaleX: size.width, y: size.height))
        return card.cropping(to: frame) ?? card
    }

    /// How alike two pictures of upright cards are. 1 if they're the same, and around 0 if they have nothing in common.
    private static func similarity(of first: CGImage, to second: CGImage) -> Double {
        guard let firstPixels = pixels(of: first), let secondPixels = pixels(of: second) else { return 0 }
        return similarity(of: firstPixels, to: secondPixels)
    }

    private static func image(at url: URL) async -> CGImage? {
        guard let (data, _) = try? await ScryfallClient.session.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// The red, green, and blue values. Each of the three averages 0 and varies by 1, which evens out the light.
    private static func pixels(of image: CGImage) -> [Double]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        return (0..<3).flatMap { channel in
            let values = stride(from: channel, to: bytes.count, by: 4).map { Double(bytes[$0]) }
            let average = values.reduce(0, +) / Double(values.count)
            let deviation = (values.reduce(0) { $0 + pow($1 - average, 2) } / Double(values.count)).squareRoot()
            return values.map { ($0 - average) / max(deviation, 1) }
        }
    }

    private static func similarity(of first: [Double], to second: [Double]) -> Double {
        zip(first, second).reduce(0) { $0 + $1.0 * $1.1 } / Double(first.count)
    }
}
