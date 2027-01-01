import AVFoundation
import SwiftUI

/// Shows what the camera sees, with a shimmer over the cards that are being looked up.
struct CameraPreview: UIViewRepresentable {
    let scanner: CardScanner
    let cards: [CardCamera.Card]
    let states: [UUID: CardScanner.CardState]
    let motion: CardMotion

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView(camera: scanner.camera, motion: motion)
        scanner.preview = view
        return view
    }

    func updateUIView(_ view: CameraPreviewView, context: Context) {
        view.show(cards, states: states)
    }
}

final class CameraPreviewView: UIView {
    /// How long the light of the shimmer takes for the whole view, and how wide it is. Like in `Shimmer`.
    private static let shimmerDuration = 1.4
    private static let lightWidth: CGFloat = 160

    override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    /// Covers the whole view, so that the light passes over all of the cards together. Its mask only shows it on those.
    private let shimmer = CALayer()
    private let light = CAGradientLayer()
    /// The parts of the mask for each card.
    private var shimmerMasks: [UUID: CAShapeLayer] = [:]
    private var states: [UUID: CardScanner.CardState] = [:]
    private let motion: CardMotion
    private var updateLink: UIUpdateLink?
    private var lastUpdateTime: TimeInterval?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?

    init(camera: CardCamera, motion: CardMotion) {
        self.motion = motion
        super.init(frame: .zero)
        previewLayer.session = camera.session
        previewLayer.videoGravity = .resizeAspectFill
        if let device = camera.device {
            keepUpright(device)
        }
        shimmer.backgroundColor = UIColor.systemGray.withAlphaComponent(0.35).cgColor
        shimmer.mask = CALayer()
        light.colors = [0, 0.6, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        shimmer.addSublayer(light)
        layer.addSublayer(shimmer)

        let updateLink = UIUpdateLink(view: self) { [weak self] _, info in
            self?.moveShapes(at: info.modelTime)
        }
        updateLink.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        updateLink.isEnabled = true
        self.updateLink = updateLink
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard shimmer.frame != bounds else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shimmer.frame = bounds
        shimmer.mask?.frame = bounds
        // Tall enough to still reach the top and bottom while it's tilted.
        light.bounds = CGRect(x: 0, y: 0, width: Self.lightWidth, height: bounds.height * 1.3)
        light.position = CGPoint(x: -Self.lightWidth, y: bounds.midY)
        light.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 18))
        CATransaction.commit()

        let animation = CABasicAnimation(keyPath: "position.x")
        // The tilt makes it wider.
        animation.fromValue = -Self.lightWidth
        animation.toValue = bounds.width + Self.lightWidth
        animation.duration = Self.shimmerDuration
        animation.repeatCount = .infinity
        // Otherwise it would stop for good when the app goes to the background.
        animation.isRemovedOnCompletion = false
        light.add(animation, forKey: "shimmer")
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
        let quad = convertedQuad(quad)
        return quad.corners.allSatisfy(bounds.contains) ? quad : nil
    }

    private func convertedQuad(_ quad: Quad) -> Quad {
        Quad(corners: quad.corners.map(previewLayer.layerPointConverted(fromCaptureDevicePoint:)))
    }

    /// Whether something the camera sees is large and in the middle, so that it's probably what the user is pointing it at.
    func isInFocus(_ quad: Quad) -> Bool {
        guard let quad = visibleQuad(quad) else { return false }
        return quad.longestSide > bounds.height * 0.35
            && bounds.insetBy(dx: bounds.width / 4, dy: bounds.height / 4).contains(quad.center)
    }

    func show(_ cards: [CardCamera.Card], states: [UUID: CardScanner.CardState]) {
        light.isHidden = UIAccessibility.isReduceMotionEnabled
        self.states = states
        // Including the ones that are partly outside. Otherwise the shapes would flicker at the edges of the screen.
        motion.targets = cards.reduce(into: [:]) { targets, card in
            if states[card.id] != nil {
                targets[card.id] = convertedQuad(card.quad)
            }
        }
        updateLink?.requiresContinuousUpdates = !motion.isIdle
    }

    private func moveShapes(at time: TimeInterval) {
        guard !motion.isIdle else {
            lastUpdateTime = nil
            return
        }
        motion.advance(by: lastUpdateTime.map { min(max(time - $0, 0), 0.1) } ?? 0)
        lastUpdateTime = time
        updateLink?.requiresContinuousUpdates = !motion.isIdle

        for (id, mask) in shimmerMasks where motion.quads[id] == nil {
            mask.removeFromSuperlayer()
            shimmerMasks[id] = nil
        }
        for (id, quad) in motion.quads {
            let mask = shimmerMasks[id] ?? addShimmerMask(for: id)
            mask.path = Self.path(around: quad)
            // Fades out once the card is recognized.
            mask.opacity = states[id] == .searching ? 1 : 0
        }
    }

    private func addShimmerMask(for id: UUID) -> CAShapeLayer {
        let mask = CAShapeLayer()
        shimmer.mask?.addSublayer(mask)
        // New layers don't fade in by themselves.
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.duration = 0.2
        mask.add(animation, forKey: "appearance")
        shimmerMasks[id] = mask
        return mask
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
