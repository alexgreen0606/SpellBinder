import AVFoundation
import CoreImage
import ImageIO

/// Finds and recognizes every card in photos and videos.
nonisolated struct MediaCardReader: Sendable {
    enum Event: Sendable {
        /// How much of the photo or video is done, from 0 to 1.
        case progress(Double)
        /// `picture` shows the real card, upright.
        case card(ScryfallClient.CardResult, count: Int, picture: CGImage)
        /// A card that couldn't be recognized.
        case unknownCard(picture: CGImage)
        /// Whether it's waiting for a connection.
        case waiting(Bool)
    }

    enum ReadingError: Error {
        case unreadable
    }

    /// Photos can have even more pixels, but that takes a lot of memory and wouldn't make the cards easier to read.
    private static let maxPhotoSize = 6000
    /// How much larger to cut out a card for each time it's read. The edges aren't always found exactly.
    private static let margins: [CGFloat] = [0, 0.012, -0.012, 0.025]
    /// The seconds between the frames of a video that count.
    private static let frameInterval = 0.1
    /// The seconds before reading the same card in a video again.
    private static let readingInterval = 0.2
    /// The seconds that two cards have to be in view together to be different copies.
    private static let minimumOverlap = 0.3

    /// Called with everything that it finds, in order.
    let onEvent: @Sendable (Event) async -> Void

    private let pacer = RequestPacer()

    init(onEvent: @escaping @Sendable (Event) async -> Void) {
        self.onEvent = onEvent
    }

    // MARK: - Photos

    /// Every card in a photo counts as its own copy.
    @concurrent
    func readPhoto(_ data: Data) async throws {
        guard let photo = Self.photo(from: data) else { throw ReadingError.unreadable }
        let quads = PhotoCardDetector().quads(in: photo)
        let frame = CIImage(cgImage: photo)
        let cropper = CardCropper()
        for (index, quad) in quads.enumerated() {
            try Task.checkCancellation()
            await onEvent(.progress(Double(index) / Double(quads.count)))
            try await readCard(at: quad.startingWithShortSide, in: frame, with: cropper)
        }
        await onEvent(.progress(1))
    }

    private func readCard(at quad: Quad, in frame: CIImage, with cropper: CardCropper) async throws {
        var recognition = CardRecognition()
        var picture: CGImage?
        for margin in Self.margins {
            guard let croppedPicture = cropper.crop(quad.expanded(by: margin), from: frame) else { continue }
            let reading = await CardTextReader.read(croppedPicture)
            recognition.add(reading?.text)
            if let reading {
                picture = reading.isUpsideDown ? croppedPicture.turnedAround() : croppedPicture
            } else if picture == nil, recognition.readingCount > 1 {
                // It's just something with the shape of a card, or the back of one.
                return
            }
            if let picture, let query = recognition.query(acceptsName: false, isFinal: false) {
                if let card = try await printing(for: query, picture: picture) {
                    await onEvent(.card(card, count: 1, picture: picture))
                    return
                }
                recognition.noteFailure()
            }
        }
        guard let picture, recognition.text.isProbablyCard else { return }
        if let query = recognition.query(acceptsName: true, isFinal: true),
           let card = try await printing(for: query, picture: picture) {
            await onEvent(.card(card, count: 1, picture: picture))
        } else {
            await onEvent(.unknownCard(picture: picture))
        }
    }

    /// Upright, no matter how the camera was held.
    private static func photo(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPhotoSize,
        ] as CFDictionary)
    }

    // MARK: - Videos

    /// A card that's followed through a video.
    private struct Track {
        let start: TimeInterval
        /// When it was last seen.
        var end: TimeInterval
        var sightingCount = 0
        var recognition = CardRecognition()
        /// The one with the most text.
        var picture: CGImage?
        var nextReading: TimeInterval
        var card: ScryfallClient.CardResult?

        /// Whether both were in view at the same time, so they can't be the same card.
        func overlaps(_ other: Track) -> Bool {
            min(end, other.end) - max(start, other.start) >= MediaCardReader.minimumOverlap
        }
    }

    /// The same card can come into view several times, so copies only count if they're in view together.
    @concurrent
    func readVideo(at url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ReadingError.unreadable
        }
        let duration = try await asset.load(.duration).seconds
        let detector = CardDetector()
        let cropper = CardCropper()
        var tracker = CardTracker()
        var tracks: [UUID: Track] = [:]
        var reportedCounts: [UUID: Int] = [:]
        var lastTime = -Double.infinity

        try await forEachFrame(of: videoTrack, in: asset) { pixelBuffer, time in
            guard time - lastTime >= Self.frameInterval else { return }
            lastTime = time
            await onEvent(.progress(min(1, max(0, time / max(duration, 0.1)))))
            let size = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
            let interior = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.02, dy: size.height * 0.02)
            for card in tracker.update(with: detector.quads(in: pixelBuffer), at: time) {
                guard let quad = tracker.sighting(of: card.id) else { continue }
                var track = tracks[card.id] ?? Track(start: time, end: time, nextReading: time)
                track.end = time
                track.sightingCount += 1
                // The ones at the edge are probably cut off.
                if track.card == nil, time >= track.nextReading, quad.corners.allSatisfy(interior.contains) {
                    track.nextReading = time + Self.readingInterval
                    let picture = cropper.crop(quad.startingWithShortSide, from: CIImage(cvPixelBuffer: pixelBuffer))
                    if let picture, let card = try await read(picture, for: &track) {
                        track.card = card
                        if reportedCounts[card.id] == nil, let picture = track.picture {
                            reportedCounts[card.id] = 1
                            await onEvent(.card(card, count: 1, picture: picture))
                        }
                    }
                }
                tracks[card.id] = track
            }
        }

        try await settle(Array(tracks.values), reportedCounts: reportedCounts)
        await onEvent(.progress(1))
    }

    /// Reads a card once, and looks it up if its set and number are clear. Other frames can show it better.
    private func read(_ picture: CGImage, for track: inout Track) async throws -> ScryfallClient.CardResult? {
        guard let reading = await CardTextReader.read(picture) else {
            track.recognition.add(nil)
            return nil
        }
        let hadNumber = track.recognition.text.identifiesPrinting
        track.recognition.add(reading.text)
        if track.picture == nil || (reading.text.identifiesPrinting && !hadNumber) {
            track.picture = reading.isUpsideDown ? picture.turnedAround() : picture
        }
        guard let bestPicture = track.picture,
              let query = track.recognition.query(acceptsName: false, isFinal: false)
        else { return nil }
        let card = try await printing(for: query, picture: bestPicture)
        if card == nil {
            track.recognition.noteFailure()
        }
        return card
    }

    /// Once the video is over, counts the copies and goes on with less for the cards that weren't clear.
    private func settle(_ tracks: [Track], reportedCounts: [UUID: Int]) async throws {
        var reportedCounts = reportedCounts
        var knownTracks = tracks.filter { $0.card != nil }
        var unknownPictures: [CGImage] = []
        let unclearTracks = tracks
            // The rest are glimpses of cards, or just shapes.
            .filter { $0.card == nil && $0.sightingCount >= 3 && $0.recognition.text.isProbablyCard }
            .sorted { $0.start < $1.start }
        for var track in unclearTracks {
            try Task.checkCancellation()
            guard let picture = track.picture else { continue }
            // The camera may have come back to it.
            let earlierTracks = knownTracks.filter { !$0.overlaps(track) }
            guard !earlierTracks.contains(where: { $0.card.map(track.recognition.text.identifies) == true }),
                  !(earlierTracks.compactMap(\.picture) + unknownPictures)
                    .contains(where: { CardPictureComparison.isSameCard($0, picture) })
            else { continue }
            guard let query = track.recognition.query(acceptsName: true, isFinal: true),
                  let card = try await printing(for: query, picture: picture)
            else {
                unknownPictures.append(picture)
                await onEvent(.unknownCard(picture: picture))
                continue
            }
            // Without a clear set and number, it's more likely the same card than another printing of it.
            guard !earlierTracks.contains(where: { $0.card?.name == card.name }) else { continue }
            track.card = card
            knownTracks.append(track)
            if reportedCounts[card.id] == nil {
                reportedCounts[card.id] = 1
                await onEvent(.card(card, count: 1, picture: picture))
            }
        }

        for (cardID, tracks) in Dictionary(grouping: knownTracks, by: { $0.card?.id }) {
            guard let cardID, let card = tracks[0].card, let picture = tracks[0].picture else { continue }
            let count = tracks.map { track in tracks.count { $0.overlaps(track) } }.max() ?? 1
            let missingCount = count - (reportedCounts[cardID] ?? 0)
            if missingCount > 0 {
                await onEvent(.card(card, count: missingCount, picture: picture))
            }
        }
    }

    /// A frame of a video. Nothing changes it once it's read.
    private struct Frame: @unchecked Sendable {
        let pixelBuffer: CVPixelBuffer?
        let time: CMTime
    }

    private func forEachFrame(
        of track: AVAssetTrack,
        in asset: AVAsset,
        perform action: (CVPixelBuffer, TimeInterval) async throws -> Void
    ) async throws {
        var start = CMTime.zero
        var remainingTries = 5
        while true {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            ])
            reader.timeRange = CMTimeRange(start: start, duration: .positiveInfinity)
            let provider = reader.outputProvider(for: output)
            do {
                try reader.start()
                while let sample = try await provider.next() {
                    try Task.checkCancellation()
                    let frame = sample.withUnsafeSampleBuffer {
                        Frame(pixelBuffer: $0.imageBuffer, time: $0.presentationTimeStamp)
                    }
                    guard let pixelBuffer = frame.pixelBuffer else { continue }
                    start = frame.time
                    try await action(pixelBuffer, frame.time.seconds)
                }
                return
            } catch {
                try Task.checkCancellation()
                // Going to another app stops it. This continues where it was.
                remainingTries -= 1
                guard remainingTries > 0 else { throw error }
                try await Task.sleep(for: .seconds(0.5))
            }
        }
    }

    // MARK: - Lookup

    /// Waits until Scryfall answers, so that no cards get lost without a connection.
    private func printing(
        for query: CardRecognition.Query,
        picture: CGImage
    ) async throws -> ScryfallClient.CardResult? {
        var isWaiting = false
        while true {
            var card: ScryfallClient.CardResult?
            do {
                card = try await CardMatcher.printing(for: query, picture: picture, pacer: pacer)
            } catch {
                try Task.checkCancellation()
                let responseError = error as? ScryfallClient.ResponseError
                // Anything else is about this card, and would happen again.
                if error is URLError || responseError?.isTemporary == true {
                    isWaiting = true
                    await onEvent(.waiting(true))
                    try await Task.sleep(for: .seconds(responseError?.isRateLimit == true ? 15 : 2))
                    continue
                }
            }
            if isWaiting {
                await onEvent(.waiting(false))
            }
            return card
        }
    }
}

nonisolated private extension CardText {
    /// Whether there's enough text for a card, and not just for something with the same shape.
    var isProbablyCard: Bool {
        identifiesPrinting || hasCredits || nameLines.contains { $0.count(where: \.isLetter) > 3 }
    }
}
