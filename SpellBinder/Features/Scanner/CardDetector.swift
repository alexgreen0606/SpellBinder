import CoreGraphics
import CoreVideo
import Vision

/// Finds rectangles with the proportions of a Magic card.
nonisolated struct CardDetector {
    /// Cards look shorter or narrower when they’re tilted, and sleeves change their proportions a little.
    private static let aspectRatios: ClosedRange<Float> = 0.6...0.9

    private let request: VNDetectRectanglesRequest = {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = aspectRatios.lowerBound
        request.maximumAspectRatio = aspectRatios.upperBound
        request.quadratureTolerance = 25
        request.minimumSize = 0.15
        request.minimumConfidence = 0.5
        // Enough for a page of a binder, because parts of the cards count too.
        request.maximumObservations = 30
        return request
    }()

    /// The rectangles in a frame, in pixels from its top left.
    func quads(in pixelBuffer: CVPixelBuffer) -> [Quad] {
        quads(
            with: VNImageRequestHandler(cvPixelBuffer: pixelBuffer),
            size: CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
        )
    }

    func quads(in image: CGImage) -> [Quad] {
        quads(with: VNImageRequestHandler(cgImage: image), size: CGSize(width: image.width, height: image.height))
    }

    private func quads(with handler: VNImageRequestHandler, size: CGSize) -> [Quad] {
        // An image that fails is no different from one without any cards.
        try? handler.perform([request])
        let rectangles = (request.results ?? []).filter { rectangle in
            // Otherwise it's probably the edges of the frame itself.
            max(rectangle.boundingBox.width, rectangle.boundingBox.height) < 0.95
        }
        return rectangles.map { rectangle in
            Quad(
                corners: [rectangle.topLeft, rectangle.topRight, rectangle.bottomRight, rectangle.bottomLeft].map {
                    CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height)
                }
            )
        }
    }
}
