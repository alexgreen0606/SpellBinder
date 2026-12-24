import SwiftUI

/// What a large card can be swiped to.
enum CardDetailVariants {
    /// The card's other face, then its other artworks.
    case artworks
    /// The front of every printing in the same order as `CardVariantPicker`, with the card among them.
    case printings
}

/// A large card hovering over the dimmed screen, in a horizontal scroll with its variants. Tapping
/// anywhere closes it.
///
/// The card zooms out of `sourceFrame` when the view appears and back into it on close, so present
/// this view without an animation and over a clear background.
struct CardDetailView: View {
    private enum VariantState {
        case loading
        case loaded
        case failed
    }

    let card: ScryfallClient.CardResult
    let variants: CardDetailVariants
    /// Where the card sits on the presenting screen, in global coordinates. Fades instead if `nil`.
    let sourceFrame: CGRect?
    /// The card's image if it has already loaded, so the zoom never starts from a blank card.
    let image: Image?
    /// Whether the presenting screen should hide its copy of the card.
    @Binding var isSourceHidden: Bool
    /// Called when the user swipes to another printing, which the presenting screen then has to show in
    /// place of its copy of the card. If `nil`, that stays the same.
    let onCardChange: ((ScryfallClient.CardResult) -> Void)?
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var faces: [ScryfallClient.CardFace]
    @State private var currentFaceID: String?
    /// The printing each face belongs to.
    @State private var cardsByFaceID: [String: ScryfallClient.CardResult]
    /// The printing that the presenting screen shows.
    @State private var sourceCard: ScryfallClient.CardResult
    @State private var variantState = VariantState.loading
    @State private var isZoomed = false
    /// The other cards stay hidden while the current one zooms.
    @State private var showsNeighbors = false
    @State private var isClosing = false

    init(
        card: ScryfallClient.CardResult,
        variants: CardDetailVariants = .artworks,
        sourceFrame: CGRect?,
        image: Image?,
        isSourceHidden: Binding<Bool>,
        onCardChange: ((ScryfallClient.CardResult) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.card = card
        self.variants = variants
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

    /// The frame to zoom from and to, unless the view should fade instead.
    private var zoomFrame: CGRect? {
        reduceMotion ? nil : sourceFrame
    }

    /// Whether the current face is the one that the presenting screen shows.
    private var isShowingSourceFace: Bool {
        currentFaceID == sourceCard.faces.first?.id
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            // Leaves a sliver of the neighboring cards visible on each side.
            let cardWidth = max(1, min(frame.width - 48, frame.height * CardShape.aspectRatio))

            carousel(cardWidth: cardWidth, size: frame.size)
                .scaleEffect(isZoomed ? 1 : (zoomFrame?.width ?? cardWidth) / cardWidth)
                .offset(isZoomed ? .zero : offset(from: frame))
                .opacity(carouselOpacity)
        }
        .background {
            Color.black
                .opacity(isZoomed ? 0.6 : 0)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear {
            isSourceHidden = zoomFrame != nil
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
                isZoomed = true
            } completion: {
                guard !isClosing else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    showsNeighbors = true
                }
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

    private func carousel(cardWidth: CGFloat, size: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(faces) { face in
                    CardImageView(
                        name: face.name,
                        url: face.images.normal,
                        largeURL: face.images.large,
                        // The original face reuses the image that's already on screen.
                        placeholder: face.id == card.faces.first?.id ? image : nil
                    )
                    .frame(width: cardWidth)
                    .opacity(showsNeighbors || face.id == currentFaceID ? 1 : 0)
                }
                if variantState != .loaded {
                    variantStatus
                        // The stack assumes that everything in it is as wide as what it has shown so far.
                        // Anything else moves the current card when others are added before it.
                        .frame(width: cardWidth, alignment: .leading)
                        .opacity(showsNeighbors ? 1 : 0)
                }
            }
            .scrollTargetLayout()
            .frame(height: size.height)
        }
        .contentMargins(.horizontal, (size.width - cardWidth) / 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $currentFaceID, anchor: .center)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .contentShape(.rect)
        .onTapGesture(perform: close)
    }

    /// Stays opaque while zooming, unless there's no frame to zoom to or a different artwork
    /// has to give way to the presenting screen's one as it lands.
    private var carouselOpacity: Double {
        if isZoomed { return 1 }
        return zoomFrame == nil || (isClosing && !isShowingSourceFace) ? 0 : 1
    }

    private func offset(from frame: CGRect) -> CGSize {
        guard let zoomFrame else { return .zero }
        return CGSize(width: zoomFrame.midX - frame.midX, height: zoomFrame.midY - frame.midY)
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        if !isShowingSourceFace {
            isSourceHidden = false
        }
        withAnimation(.easeOut(duration: 0.1)) {
            showsNeighbors = false
        }
        withAnimation(.smooth(duration: 0.35)) {
            isZoomed = false
        } completion: {
            isSourceHidden = false
            onClose()
        }
    }

    @ViewBuilder
    private var variantStatus: some View {
        switch variantState {
        case .loading:
            ProgressView()
                .tint(.white)
                .padding()
        case .loaded:
            EmptyView()
        case .failed:
            VStack(spacing: 12) {
                Text("Couldn’t load other versions.")
                Button("Try Again") {
                    Task { await loadVariants() }
                }
            }
            .padding()
            .foregroundStyle(.white)
        }
    }

    private func loadVariants() async {
        guard let oracleID = card.oracleID else {
            variantState = .loaded
            return
        }

        variantState = .loading
        do {
            switch variants {
            case .artworks:
                try await loadArtworks(oracleID: oracleID)
            case .printings:
                showPrintings(try await ScryfallClient.allPrintings(oracleID: oracleID))
            }
            variantState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            variantState = .failed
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
