import AVFoundation
import CoreImage

/// Runs the back camera and looks for cards in what it sees.
nonisolated final class CardCamera: NSObject, @unchecked Sendable {
    /// A card that's in view. Its corners go from 0 to 1 across the camera's unrotated picture.
    typealias Card = CardTracker.Card

    /// A picture of just the card, taller than it's wide.
    struct Picture: Sendable {
        var image: CGImage
        /// Where the card is, starting with what's the top left of `image`. The same coordinates as for a `Card`.
        var quad: Quad
    }

    /// Light at full power reflects too much to read a card.
    private static let torchLevel: Float = 0.4

    let session = AVCaptureSession()
    /// The first of these that the device has. The ones with several lenses switch to the one that can
    /// focus on a card up close.
    let device = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera],
        mediaType: .video,
        position: .back
    ).devices.first

    private let output = AVCaptureVideoDataOutput()
    /// Starting and stopping the session takes a while, so it can't happen on the main thread.
    private let sessionQueue = DispatchQueue(label: "CardCamera.session")
    private let frameQueue = DispatchQueue(label: "CardCamera.frames", qos: .userInitiated)

    // Only used on `sessionQueue`.
    private var isTorchOn = false

    // Only used on `frameQueue`.
    private let detector = CardDetector()
    private var tracker = CardTracker()
    private var continuation: AsyncStream<[Card]>.Continuation?
    private var latestFrame: CVPixelBuffer?
    private let cropper = CardCropper()

    /// Connects the camera. Returns whether it can be used.
    @concurrent
    func prepare() async -> Bool {
        sessionQueue.sync {
            guard session.inputs.isEmpty else { return true }
            guard let device, connect(device) else { return false }
            // Has to come after connecting, which resets the zoom.
            focusOnCards(with: device)
            // The light goes out while another app is in front.
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(sessionDidResume),
                name: AVCaptureSession.interruptionEndedNotification,
                object: session
            )
            return true
        }
    }

    private func connect(_ device: AVCaptureDevice) -> Bool {
        guard let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        // The set's code and number are tiny.
        if let preset = [.hd4K3840x2160, .hd1920x1080].first(where: session.canSetSessionPreset) {
            session.sessionPreset = preset
        }
        output.setSampleBufferDelegate(self, queue: frameQueue)
        return true
    }

    private func focusOnCards(with device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if device.isAutoFocusRangeRestrictionSupported {
            device.autoFocusRangeRestriction = .near
        }
        // Cameras with several lenses start zoomed out to the ultra-wide one.
        if device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
           let zoomFactor = device.virtualDeviceSwitchOverVideoZoomFactors.first {
            device.videoZoomFactor = CGFloat(truncating: zoomFactor)
        }
    }

    /// Turns the light on or off. It's only on while the camera runs.
    func setTorch(_ isOn: Bool) {
        sessionQueue.async {
            self.isTorchOn = isOn
            self.updateTorch()
        }
    }

    @objc private func sessionDidResume() {
        sessionQueue.async {
            self.updateTorch()
        }
    }

    private func updateTorch() {
        guard session.isRunning, let device, device.hasTorch, device.isTorchAvailable,
              (try? device.lockForConfiguration()) != nil
        else { return }
        defer { device.unlockForConfiguration() }
        if isTorchOn {
            try? device.setTorchModeOn(level: Self.torchLevel)
        } else {
            device.torchMode = .off
        }
    }

    /// Every card in view, updated with each frame. The camera runs for as long as this is used.
    func cards() -> AsyncStream<[Card]> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            frameQueue.async {
                self.tracker = CardTracker()
                self.continuation = continuation
            }
            sessionQueue.async {
                self.session.startRunning()
                self.updateTorch()
            }
            continuation.onTermination = { _ in
                self.sessionQueue.async {
                    self.session.stopRunning()
                }
                self.frameQueue.async {
                    self.latestFrame = nil
                }
            }
        }
    }

    /// A picture of a card from the latest frame. `nil` if the card wasn't found in that.
    func picture(of cardID: UUID) async -> Picture? {
        await withCheckedContinuation { continuation in
            frameQueue.async {
                continuation.resume(returning: self.latestPicture(of: cardID))
            }
        }
    }

    /// Only call this on `frameQueue`.
    private func latestPicture(of cardID: UUID) -> Picture? {
        guard let latestFrame, var quad = tracker.sighting(of: cardID)?.startingWithShortSide else { return nil }
        // The left of the unrotated picture is the top of a phone, so this is probably the top of the card.
        if quad.corners[0].x + quad.corners[1].x > quad.corners[2].x + quad.corners[3].x {
            quad = quad.rotated(by: 2)
        }
        let frame = CIImage(cvPixelBuffer: latestFrame)
        guard let image = cropper.crop(quad, from: frame) else { return nil }
        return Picture(image: image, quad: quad.normalized(in: frame.extent.size))
    }
}

nonisolated extension CardCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = sampleBuffer.imageBuffer else { return }
        latestFrame = pixelBuffer
        let size = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
        let cards = tracker.update(
            with: detector.quads(in: pixelBuffer),
            at: sampleBuffer.presentationTimeStamp.seconds
        )
        continuation?.yield(
            cards.map { card in
                var card = card
                card.quad = card.quad.normalized(in: size)
                return card
            }
        )
    }
}

nonisolated private extension Quad {
    func normalized(in size: CGSize) -> Quad {
        Quad(corners: corners.map { CGPoint(x: $0.x / size.width, y: $0.y / size.height) })
    }
}
