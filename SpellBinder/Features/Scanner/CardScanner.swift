import AVFoundation
import Observation
import SwiftUI

/// Asks for the camera, keeps up with the cards that it sees, and finds out which ones they are.
@Observable
final class CardScanner {
    enum Phase {
        case starting
        case scanning
        /// The user doesn't allow using the camera.
        case denied
        case unavailable
    }

    /// How far along a card in view is.
    enum CardState {
        /// It's surely a card, but it isn't known yet which one.
        case searching
        /// It was recognized, even if it doesn't count again.
        case identified
    }

    /// Why a card that's in view isn't recognized.
    enum Problem {
        case unreadable
        case noConnection
    }

    /// A printing that was recognized, and what the camera saw.
    struct ScannedCard {
        let printing: ScryfallClient.CardResult
        /// The printing's image, if it could load. Only for a scanner that stops at each card.
        let image: Image?
        /// The real card, upright.
        let picture: Image
        /// Where it is in the preview, starting with the card's top left corner. `nil` if it's gone.
        let quad: Quad?
    }

    /// What's known so far about a card in view.
    private struct Attempt {
        var recognition = CardRecognition()
        var nextTry = ContinuousClock.now

        /// Whether it should have been recognized by now.
        var isProblem: Bool { recognition.readingCount >= CardScanner.problemReadingCount }
    }

    /// A card that was already recognized.
    private struct KnownCard {
        let printing: ScryfallClient.CardResult
        /// The one in view that it is, or the last one that it was.
        var cardID: UUID
        /// What the camera saw. `nil` once it's out of view.
        var picture: CGImage?
    }

    /// Whether it goes on after each card and tells copies apart, instead of stopping.
    private let isContinuous: Bool
    private(set) var phase = Phase.starting
    private(set) var cards: [CardCamera.Card] = []
    /// Leaves out everything in view that only has the shape of a card so far.
    private(set) var states: [UUID: CardState] = [:]
    private(set) var problem: Problem?
    var isFlashOn = false {
        didSet { camera.setTorch(isFlashOn) }
    }
    var hasFlash: Bool { camera.device?.hasTorch == true }

    @ObservationIgnored let camera = CardCamera()
    /// Knows which cards are visible.
    @ObservationIgnored weak var preview: CameraPreviewView?
    @ObservationIgnored private var attempts: [UUID: Attempt] = [:]
    /// These don't count again until no cards have been in view for a moment.
    @ObservationIgnored private var knownCards: [KnownCard] = []
    /// When each card in view appeared.
    @ObservationIgnored private var firstSightings: [UUID: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var lastCardTime = ContinuousClock.now
    /// Many cards in a row would be too many requests.
    @ObservationIgnored private let pacer: RequestPacer?

    /// How many times to read a card before going on without its set or number. Old ones don't have those.
    private static let patientReadingCount = 3
    /// How many times to read a card before going on with a set or number that doesn't match its name.
    private static let finalReadingCount = 5
    /// How many times to read a card before there seems to be a problem.
    private static let problemReadingCount = 8
    /// How long two cards have to be in view together to be different copies. Longer than it takes to notice that a card is gone.
    private static let minimumOverlap = Duration.milliseconds(600)

    init(isContinuous: Bool = false) {
        self.isContinuous = isContinuous
        pacer = isContinuous ? RequestPacer() : nil
    }

    /// Scans until it's canceled, or until it recognizes a card if it isn't continuous. The first time, this asks for access to
    /// the camera.
    func scan(onScan: (ScannedCard) -> Void) async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            phase = .denied
            return
        }
        Task { await CardTextReader.prepare() }
        guard await camera.prepare() else {
            phase = .unavailable
            return
        }
        guard !Task.isCancelled else { return }
        phase = .scanning
        attempts = [:]
        firstSightings = [:]
        lastCardTime = .now
        let updates = Task {
            for await cards in camera.cards() {
                update(cards)
            }
        }
        defer {
            // Stops the camera.
            updates.cancel()
            cards = []
            states = [:]
            problem = nil
        }

        while !Task.isCancelled {
            if let card = nextCard(), let scannedCard = await recognize(card) {
                onScan(scannedCard)
                guard isContinuous else { return }
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    private func update(_ cards: [CardCamera.Card]) {
        guard !Task.isCancelled else { return }
        self.cards = cards
        if !cards.isEmpty {
            lastCardTime = .now
        } else if ContinuousClock.now - lastCardTime > .seconds(1) {
            knownCards = []
        }
        let ids = Set(cards.map(\.id))
        states = states.filter { ids.contains($0.key) }
        attempts = attempts.filter { ids.contains($0.key) }
        firstSightings = firstSightings.filter { ids.contains($0.key) }
        for id in ids where firstSightings[id] == nil {
            firstSightings[id] = .now
        }
        for index in knownCards.indices where !ids.contains(knownCards[index].cardID) {
            knownCards[index].picture = nil
        }
        if attempts.isEmpty {
            problem = nil
        }
    }

    /// The stable card that was read the least, or the largest one of those. The ones that are already known go last.
    private func nextCard() -> CardCamera.Card? {
        let now = ContinuousClock.now
        return cards
            .filter { card in
                card.isStable && attempts[card.id].map { $0.nextTry <= now } ?? true
                    && preview?.visibleQuad(card.quad) != nil
            }
            .min { first, second in
                let areKnown = [first, second].map { card in knownCards.contains { $0.cardID == card.id } }
                guard areKnown[0] == areKnown[1] else { return areKnown[1] }
                let counts = [first, second].map { attempts[$0.id]?.recognition.readingCount ?? 0 }
                return counts[0] == counts[1] ? first.quad.area > second.quad.area : counts[0] < counts[1]
            }
    }

    /// Reads a card once and looks it up if that was enough. `nil` if it needs another try.
    private func recognize(_ card: CardCamera.Card) async -> ScannedCard? {
        guard var picture = await camera.picture(of: card.id) else {
            note(nil, of: card.id)
            return nil
        }
        if let knownPicture = knownCards.last(where: { $0.cardID == card.id })?.picture,
           await Self.isSameCard(knownPicture, picture.image) {
            states[card.id] = .identified
            startOver(card.id)
            return nil
        }
        guard let reading = await CardTextReader.read(picture.image) else {
            note(nil, of: card.id)
            return nil
        }
        if reading.isUpsideDown {
            picture = CardCamera.Picture(image: picture.image.turnedAround(), quad: picture.quad.rotated(by: 2))
        }

        let recognition = note(reading.text, of: card.id)
        guard let query = recognition.query(
            acceptsName: recognition.readingCount >= Self.patientReadingCount,
            isFinal: recognition.readingCount >= Self.finalReadingCount
        ) else { return nil }
        if let known = knownCards.first(where: { query.text.identifies($0.printing) }) {
            guard let printing = newPrinting(known.printing, text: query.text, cardID: card.id) else { return nil }
            return await scannedCard(printing, card: card, picture: picture)
        }

        // If one was already identified, this is another card in the same place.
        states[card.id] = query.text.hasCardDetails ? .searching : nil
        do {
            guard let printing = try await CardMatcher.printing(for: query, picture: picture.image, pacer: pacer) else {
                attempts[card.id]?.recognition.noteFailure()
                return nil
            }
            guard let printing = newPrinting(printing, text: query.text, cardID: card.id) else { return nil }
            return await scannedCard(printing, card: card, picture: picture)
        } catch {
            guard !Task.isCancelled else { return nil }
            problem = .noConnection
            attempts[card.id]?.nextTry = .now + .seconds(2)
            return nil
        }
    }

    /// The printing of a card in view if it counts, which can be another one than what was found for its text. If it's `nil`, the
    /// card is checked again later.
    private func newPrinting(
        _ printing: ScryfallClient.CardResult,
        text: CardText,
        cardID: UUID
    ) -> ScryfallClient.CardResult? {
        let isClear = text.identifiesPrinting && text.number == printing.collectorNumber
        let matches = knownCards.indices.filter { index in
            let known = knownCards[index].printing
            // Without a clear set and number, it's more likely the same printing than another one.
            return known.id == printing.id || (!isClear && known.name == printing.name)
        }
        guard let firstMatch = matches.first else { return printing }
        if isContinuous, !matches.contains(where: { knownCards[$0].cardID == cardID }) {
            let visibleIDs = Set(cards.map(\.id))
            if let index = matches.first(where: { !visibleIDs.contains(knownCards[$0].cardID) }) {
                // The camera lost it for a moment.
                knownCards[index].cardID = cardID
            } else if let firstSighting = firstSightings[cardID] {
                // The others are still there, so it's another copy, unless one of them was just lost.
                if ContinuousClock.now - firstSighting >= Self.minimumOverlap {
                    return knownCards[firstMatch].printing
                }
                attempts[cardID]?.nextTry = firstSighting + Self.minimumOverlap
                return nil
            }
        }
        states[cardID] = .identified
        startOver(cardID)
        return nil
    }

    /// Makes a card known. `nil` if scanning was canceled.
    private func scannedCard(
        _ printing: ScryfallClient.CardResult,
        card: CardCamera.Card,
        picture: CardCamera.Picture
    ) async -> ScannedCard? {
        states[card.id] = .identified
        let image = isContinuous ? nil : await Self.image(of: printing)
        guard !Task.isCancelled else { return nil }
        knownCards.append(KnownCard(printing: printing, cardID: card.id, picture: picture.image))
        startOver(card.id)
        // It can have moved in the meantime.
        let quad = cards.first { $0.id == card.id }?.quad.aligned(to: picture.quad) ?? picture.quad
        return ScannedCard(
            printing: printing,
            image: image,
            picture: Image(decorative: picture.image, scale: 1),
            quad: preview?.visibleQuad(quad)
        )
    }

    @concurrent
    private static func isSameCard(_ first: CGImage, _ second: CGImage) async -> Bool {
        CardPictureComparison.isSameCard(first, second)
    }

    /// Remembers what was read on a card, or `nil` if that was nothing. Returns everything that's known about it now.
    @discardableResult
    private func note(_ text: CardText?, of cardID: UUID) -> CardRecognition {
        var attempt = attempts[cardID] ?? Attempt()
        attempt.recognition.add(text)
        attempt.nextTry = .now + .milliseconds(attempt.isProblem ? 1000 : 100)
        attempts[cardID] = attempt
        if states[cardID] == nil, attempt.recognition.text.hasCardDetails {
            states[cardID] = .searching
        }
        updateProblem()
        return attempt.recognition
    }

    /// Checks again after a while whether there's another card in the same place, like on top of a stack.
    private func startOver(_ cardID: UUID) {
        attempts[cardID] = Attempt(nextTry: .now + .seconds(1))
        updateProblem()
    }

    /// Any card in view can be the one with a problem. If it isn't sure that it's a card, it has to be what the user is pointing
    /// the camera at.
    private func updateProblem() {
        let hasProblem = attempts.contains { id, attempt in
            attempt.isProblem && (states[id] != nil || isInFocus(id))
        }
        problem = hasProblem ? .unreadable : nil
    }

    private func isInFocus(_ cardID: UUID) -> Bool {
        guard let card = cards.first(where: { $0.id == cardID }) else { return false }
        return preview?.isInFocus(card.quad) == true
    }

    /// Doesn't wait long for it, because the details can load it too.
    private static func image(of printing: ScryfallClient.CardResult) async -> Image? {
        guard let url = printing.images?.normal else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.5
        guard let (data, _) = try? await ScryfallClient.session.data(for: request) else { return nil }
        return await UIImage(data: data)?.byPreparingForDisplay().map(Image.init)
    }
}
