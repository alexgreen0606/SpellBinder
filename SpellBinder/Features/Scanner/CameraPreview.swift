import AVFoundation
import SwiftUI

/// Shows what the camera sees, with outlines around the cards. They're gray until a card is stable, then turn green with
/// a tap.
struct CameraPreview: UIViewRepresentable {
    let scanner: CardScanner
    let cards: [CardCamera.Card]

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView(camera: scanner.camera)
        scanner.preview = view
        return view
    }

    func updateUIView(_ view: CameraPreviewView, context: Context) {
        view.show(cards)
    }
}

final class CameraPreviewView: UIView {
    private static let searchingColor = UIColor.systemGray
    private static let stableColor = UIColor.systemGreen

    override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var outlines: [UUID: CAShapeLayer] = [:]
    /// The visible cards that have turned green.
    private var stableIDs: Set<UUID> = []
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private lazy var haptics = UIImpactFeedbackGenerator(style: .medium, view: self)

    init(camera: CardCamera) {
        super.init(frame: .zero)
        previewLayer.session = camera.session
        previewLayer.videoGravity = .resizeAspectFill
        if let device = camera.device {
            keepUpright(device)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func keepUpright(_ device: AVCaptureDevice) {
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.initial, .new]
        ) { [weak self] coordinator, _ in
            // The updates arrive on the main queue.
            MainActor.assumeIsolated {
                let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                guard let connection = self?.previewLayer.connection,
                      connection.isVideoRotationAngleSupported(angle)
                else { return }
                connection.videoRotationAngle = angle
            }
        }
    }

    /// Where a card that the camera sees is in this view. `nil` if it isn't completely visible, because the camera sees a bit
    /// more than fits on the screen.
    func visibleQuad(_ quad: Quad) -> Quad? {
        let corners = quad.corners.map(previewLayer.layerPointConverted(fromCaptureDevicePoint:))
        return corners.allSatisfy(bounds.contains) ? Quad(corners: corners) : nil
    }

    func show(_ cards: [CardCamera.Card]) {
        var visibleCards: [UUID: CardCamera.Card] = [:]
        for var card in cards {
            if let quad = visibleQuad(card.quad) {
                card.quad = quad
                visibleCards[card.id] = card
            }
        }

        for (id, outline) in outlines where visibleCards[id] == nil {
            outline.removeFromSuperlayer()
            outlines[id] = nil
        }
        for (id, card) in visibleCards {
            let outline = outlines[id] ?? addOutline(for: id)
            outline.path = Self.path(around: card.quad)
            // Fades to the new color.
            outline.strokeColor = (card.isStable ? Self.stableColor : Self.searchingColor).cgColor
        }

        let newStableIDs = Set(visibleCards.values.filter(\.isStable).map(\.id))
        if !newStableIDs.isSubset(of: stableIDs) {
            haptics.impactOccurred()
        } else if newStableIDs.count < visibleCards.count {
            haptics.prepare()
        }
        stableIDs = newStableIDs
    }

    private func addOutline(for id: UUID) -> CAShapeLayer {
        let outline = CAShapeLayer()
        outline.fillColor = nil
        outline.lineWidth = 8
        outline.lineJoin = .round
        layer.addSublayer(outline)
        outlines[id] = outline
        return outline
    }

    /// Rounds the corners like a card's.
    private static func path(around quad: Quad) -> CGPath {
        let corners = quad.corners
        let path = CGMutablePath()
        let first = corners[0]
        let last = corners[3]
        path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
        for (index, corner) in corners.enumerated() {
            path.addArc(
                tangent1End: corner,
                tangent2End: corners[(index + 1) % corners.count],
                radius: quad.longestSide * CardShape.aspectRatio * CardShape.cornerRadius
            )
        }
        path.closeSubpath()
        return path
    }
}
