import SwiftUI

/// What a large card can be swiped to.
enum CardDetailVariants {
    /// The card's other face, then its other artworks.
    case artworks
    /// The front of every printing in the same order as `CardVariantPicker`, with the card among them.
    case printings
}

/// A large card over the dimmed screen that can be swiped to its variants, which load once it appears.
///
/// Has to be presented like `CardCarousel`.
struct CardDetailView: View {
    let card: ScryfallClient.CardResult
    let variants: CardDetailVariants
    /// The finish and language that the presenting screen shows, or `nil` for the card's default ones.
    let finish: CardFinish?
    let language: CardLanguage?
    let quantity: Int
    /// Where the card's case is on the presenting screen, in global coordinates. Fades instead if
    /// `nil`.
    let sourceFrame: CGRect?
    /// The card's image if it has already loaded, so the zoom never starts from a blank card.
    let image: Image?
    /// Whether the presenting screen should hide its copy of the card.
    @Binding var isSourceHidden: Bool
    /// Called when the user swipes to another printing, which the presenting screen then has to show in
    /// place of its copy of the card. If `nil`, that stays the same.
    let onCardChange: ((ScryfallClient.CardResult) -> Void)?
    let onClose: () -> Void

    @State private var faces: [ScryfallClient.CardFace]
    @State private var currentFaceID: String?
    /// The printing each face belongs to.
    @State private var cardsByFaceID: [String: ScryfallClient.CardResult]
    /// The printing that the presenting screen shows.
    @State private var sourceCard: ScryfallClient.CardResult
    @State private var didFailToLoadVariants = false

    init(
        card: ScryfallClient.CardResult,
        variants: CardDetailVariants = .artworks,
        finish: CardFinish? = nil,
        language: CardLanguage? = nil,
        quantity: Int = 1,
        sourceFrame: CGRect?,
        image: Image?,
        isSourceHidden: Binding<Bool>,
        onCardChange: ((ScryfallClient.CardResult) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.card = card
        self.variants = variants
        self.finish = finish
        self.language = language
        self.quantity = quantity
        self.sourceFrame = sourceFrame
        self.image = image
        _isSourceHidden = isSourceHidden
        self.onCardChange = onCardChange
        self.onClose = onClose
        let faces = variants == .artworks ? card.faces : Array(card.faces.prefix(1))
        _faces = State(initialValue: faces)
        _currentFaceID = State(initialValue: faces.first?.id)
        _cardsByFaceID = State(
            initialValue: Dictionary(uniqueKeysWithValues: faces.map { ($0.id, card) })
        )
        _sourceCard = State(initialValue: card)
    }

    var body: some View {
        CardCarousel(
            items: faces.map { face in
                CardCarouselItem(
                    id: face.id,
                    name: face.name,
                    url: face.images.normal,
                    largeURL: face.images.large,
                    details: details(of: face)
                )
            },
            currentID: $currentFaceID,
            image: image,
            source: { faceID in
                sourceFrame.map { frame in
                    CardCarouselSource(
                        frame: frame,
                        isSameCard: faceID == sourceCard.faces.first?.id
                    )
                }
            },
            onHideSource: { isSourceHidden = $0 != nil },
            onClose: onClose
        ) {
            if didFailToLoadVariants {
                loadFailedMessage
            }
        }
        .onChange(of: currentFaceID) {
            guard let onCardChange, let currentFaceID, let card = cardsByFaceID[currentFaceID],
                card.id != sourceCard.id
            else { return }
            sourceCard = card
            onCardChange(card)
        }
        .task {
            await loadVariants()
        }
    }

    private func details(of face: ScryfallClient.CardFace) -> GradedCardDetails {
        let card = cardsByFaceID[face.id] ?? card
        let isSource = card.id == sourceCard.id
        return GradedCardDetails(
            of: card,
            finish: isSource ? finish : nil,
            language: isSource ? language : nil,
            quantity: quantity
        )
    }

    private var loadFailedMessage: some View {
        VStack(spacing: 12) {
            Text("Couldn’t load other versions.")
            Button("Try Again") {
                Task { await loadVariants() }
            }
        }
        .padding()
        .foregroundStyle(.white)
    }

    private func loadVariants() async {
        guard let oracleID = card.oracleID else { return }

        didFailToLoadVariants = false
        do {
            switch variants {
            case .artworks:
                try await loadArtworks(oracleID: oracleID)
            case .printings:
                showPrintings(try await ScryfallClient.allPrintings(oracleID: oracleID))
            }
        } catch {
            guard !Task.isCancelled else { return }
            didFailToLoadVariants = true
        }
    }

    private func loadArtworks(oracleID: UUID) async throws {
        var page = try await ScryfallClient.artVariants(oracleID: oracleID)
        appendNewArtworks(from: page.data)

        // Basic lands have enough artworks to need several pages.
        while let nextPage = page.nextPage {
            try await Task.sleep(for: .milliseconds(500))
            page = try await ScryfallClient.page(at: nextPage)
            appendNewArtworks(from: page.data)
        }
    }

    /// Puts the other printings around the card, which stays where it is on screen.
    private func showPrintings(_ printings: [ScryfallClient.CardResult]) {
        guard printings.contains(where: { $0.id == card.id }) else { return }
        for printing in printings {
            if let face = printing.faces.first {
                cardsByFaceID[face.id] = printing
            }
        }
        faces = printings.compactMap(\.faces.first)
    }

    /// Adds only faces whose artwork isn't already shown.
    private func appendNewArtworks(from cards: [ScryfallClient.CardResult]) {
        var seenIDs = Set(faces.map(\.id))
        var seenArtworks = Set(faces.compactMap(\.illustrationID))

        for card in cards {
            for face in card.faces where seenIDs.insert(face.id).inserted {
                if let artwork = face.illustrationID, !seenArtworks.insert(artwork).inserted {
                    continue
                }
                cardsByFaceID[face.id] = card
                faces.append(face)
            }
        }
    }
}
