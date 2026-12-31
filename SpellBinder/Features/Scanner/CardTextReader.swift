import CoreGraphics
import ImageIO
import Vision

/// Reads the name and the set's code and number on a picture of a card.
nonisolated enum CardTextReader {
    struct Reading: Sendable {
        let text: CardText
        let isUpsideDown: Bool
    }

    /// Where the name is, compared to the card's height. Vision measures from the bottom.
    private static let topRegion = CGRect(x: 0, y: 0.84, width: 1, height: 0.16)
    private static let bottomRegion = CGRect(x: 0, y: 0, width: 1, height: 0.13)

    /// Loads what's needed for reading, which can take a second. Otherwise the first card would have to wait for that.
    @concurrent
    static func prepare() async {
        let size = 100
        let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        if let image = context?.makeImage() {
            _ = read(image, orientation: .up)
        }
    }

    /// Takes a picture of just the card, taller than it's wide. `nil` if there's nothing to read.
    @concurrent
    static func read(_ image: CGImage) async -> Reading? {
        let upright = read(image, orientation: .up)
        if upright.identifiesPrinting { return Reading(text: upright, isUpsideDown: false) }
        let turned = read(image, orientation: .down)
        let isUpsideDown = turned.identifiesPrinting || upright.hasCreditsAtTop
            || (turned.hasCredits && !upright.hasCredits)
        let text = isUpsideDown ? turned : upright
        return text.nameLines.isEmpty && !text.identifiesPrinting ? nil : Reading(text: text, isUpsideDown: isUpsideDown)
    }

    private static func read(_ image: CGImage, orientation: CGImagePropertyOrientation) -> CardText {
        let top = request(in: topRegion)
        let bottom = request(in: bottomRegion)
        try? VNImageRequestHandler(cgImage: image, orientation: orientation).perform([top, bottom])
        return CardText(nameLines: lines(of: top), bottomLines: lines(of: bottom))
    }

    private static func request(in region: CGRect) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Names and set codes aren't usual words.
        request.usesLanguageCorrection = false
        request.regionOfInterest = region
        return request
    }

    /// From top to bottom.
    private static func lines(of request: VNRecognizeTextRequest) -> [String] {
        (request.results ?? [])
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string }
    }
}
