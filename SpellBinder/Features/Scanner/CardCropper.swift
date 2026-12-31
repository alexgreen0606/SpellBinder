import CoreImage
import CoreImage.CIFilterBuiltins

/// Cuts cards out of pictures and straightens them.
nonisolated struct CardCropper {
    /// How tall the result can be. Enough to read the smallest text.
    private static let maxHeight: CGFloat = 1600

    private let context = CIContext()

    /// Just the card, taller than it's wide. `quad` is in pixels from the frame's top left, and has to start with the
    /// left corner of what should be the top.
    func crop(_ quad: Quad, from frame: CIImage) -> CGImage? {
        // Core Image measures from the bottom.
        let corners = quad.corners.map { CGPoint(x: $0.x, y: frame.extent.height - $0.y) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = frame
        filter.topLeft = corners[0]
        filter.topRight = corners[1]
        filter.bottomRight = corners[2]
        filter.bottomLeft = corners[3]
        guard var card = filter.outputImage else { return nil }
        let scale = min(1, Self.maxHeight / card.extent.height)
        card = card.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return context.createCGImage(card, from: card.extent.integral)
    }
}

nonisolated extension CGImage {
    /// The same image, upside down.
    func turnedAround() -> CGImage {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return self }
        context.translateBy(x: CGFloat(width), y: CGFloat(height))
        context.rotate(by: .pi)
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? self
    }
}
