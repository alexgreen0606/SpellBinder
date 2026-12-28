import SwiftUI

/// A large card in its case, hovering over the dimmed screen, in a horizontal scroll with others. Tapping anywhere
/// closes it, except on the button below the card, which opens its details instead.
///
/// The card zooms out of its place on the presenting screen when the view appears, and the current one
/// zooms back into its own on close. So present this view without an animation and over a clear
/// background.
struct CardCarousel<Footer: View>: View {
    let items: [CardCarouselItem]
    /// The card in the center.
    @Binding var currentID: UUID?
    /// Finds where a card's case is on the presenting screen, in global coordinates. Only used right before
    /// zooming. Fades instead if it returns `nil`.
    let sourceFrame: (UUID) -> CGRect?
    /// The first card's image if it has already loaded, so the zoom never starts from a blank card.
    let image: Image?
    /// Called when the user opens a card's details, which have to take the place of this view. There's no button
    /// for that if it's `nil`.
    let onOpenDetails: ((CardDetailsRequest) -> Void)?
    /// Called with the ID of the card that the presenting screen should hide its copy of, if any.
    let onHideSource: (UUID?) -> Void
    let onClose: () -> Void
    /// Goes after the last card.
    @ViewBuilder let footer: Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card that `image` belongs to.
    @State private var firstID: UUID?
    /// Where the card zooms from, then where it zooms to.
    @State private var currentFrame: CGRect?
    @State private var isZoomed = false
    /// The other cards and the details button stay hidden while the current card zooms.
    @State private var showsNeighbors = false
    @State private var isClosing = false
    /// The height of a card's case, which depends on the size of its label's text.
    @State private var cardHeight: CGFloat = 0
    @State private var windowScene: UIWindowScene?
    /// The images that have loaded, by card ID.
    @State private var images: [UUID: Image] = [:]

    init(
        items: [CardCarouselItem],
        currentID: Binding<UUID?>,
        image: Image?,
        onOpenDetails: ((CardDetailsRequest) -> Void)? = nil,
        sourceFrame: @escaping (UUID) -> CGRect?,
        onHideSource: @escaping (UUID?) -> Void,
        onClose: @escaping () -> Void,
        @ViewBuilder footer: () -> Footer
    ) {
        self.items = items
        _currentID = currentID
        self.image = image
        self.onOpenDetails = onOpenDetails
        self.sourceFrame = sourceFrame
        self.onHideSource = onHideSource
        self.onClose = onClose
        self.footer = footer()
        _firstID = State(initialValue: currentID.wrappedValue)
        _currentFrame = State(initialValue: currentID.wrappedValue.flatMap(sourceFrame))
    }

    private var zoomDuration: Double { 0.4 }

    private var detailsButtonHeight: CGFloat { 48 }
    /// The space between a card and the details button.
    private var detailsButtonSpacing: CGFloat { 20 }

    /// The place to zoom from or to, unless the view should fade instead.
    private var zoomFrame: CGRect? {
        reduceMotion ? nil : currentFrame
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            // The card stays in the center, so there has to be as much space above it as the button needs below.
            let buttonSpace = onOpenDetails == nil ? 0 : detailsButtonHeight + detailsButtonSpacing
            let maxCardHeight = frame.height - 2 * buttonSpace
            // Leaves a sliver of the neighboring cards visible on each side.
            let cardWidth = max(1, min(frame.width - 48, LargeGradedCardMetrics.maxWidth(forHeight: maxCardHeight)))

            carousel(cardWidth: cardWidth, size: frame.size)
                .scaleEffect(isZoomed ? 1 : (zoomFrame?.width ?? cardWidth) / cardWidth)
                .offset(isZoomed ? .zero : offset(from: frame))
                .opacity(carouselOpacity)
                // VoiceOver would start with the button otherwise.
                .accessibilitySortPriority(1)
            let cardFrame = CGRect(
                x: frame.midX - cardWidth / 2,
                y: frame.midY - cardHeight / 2,
                width: cardWidth,
                height: cardHeight
            )
            detailsButton(cardFrame: cardFrame)
                .frame(maxWidth: .infinity)
                .offset(y: (frame.height + cardHeight) / 2 + detailsButtonSpacing)
        }
        .background {
            CardCarouselBackdrop()
                .opacity(isZoomed ? 1 : 0)
                .onTapGesture(perform: close)
        }
        .onWindowSceneChange { windowScene = $0 }
        // Otherwise each view inside would be modal, and the button would hide the cards from VoiceOver.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear {
            hideSource()
            withAnimation(.spring(duration: zoomDuration, bounce: 0.15)) {
                isZoomed = true
            }
        }
        .task {
            // The animation's completion can come much later, if the first card isn't near the start of a long
            // stack.
            try? await Task.sleep(for: .seconds(zoomDuration))
            guard !Task.isCancelled, !isClosing else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                showsNeighbors = true
            }
        }
    }

    /// Opens the details of the card in the center. There's none while the footer is there instead.
    @ViewBuilder
    private func detailsButton(cardFrame: CGRect) -> some View {
        if let onOpenDetails, showsNeighbors, !isClosing, let item = items.first(where: { $0.id == currentID }) {
            Button {
                onOpenDetails(
                    CardDetailsRequest(
                        item: item,
                        image: images[item.id] ?? (item.id == firstID ? image : nil),
                        frame: cardFrame,
                        scene: windowScene
                    )
                )
            } label: {
                Label("Card Details", systemImage: "info.circle")
                    .fontWeight(.medium)
                    .padding(.horizontal, 20)
                    .frame(height: detailsButtonHeight)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassBackground(in: .capsule)
            // Any larger, and the text wouldn't fit in the button.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .transition(.opacity)
        }
    }

    private func carousel(cardWidth: CGFloat, size: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(items) { item in
                    LargeGradedCard(
                        details: item.details,
                        width: cardWidth,
                        smallWidth: item.id == currentID ? zoomFrame?.width : nil,
                        isZoomed: isZoomed
                    ) {
                        CardImageView(
                            name: item.name,
                            url: item.url,
                            largeURL: item.largeURL,
                            // The first card reuses the image that's already on screen.
                            placeholder: item.id == firstID ? image : nil,
                            onLoad: { images[item.id] = $0 }
                        )
                    }
                    // Any larger, and the label wouldn't fit above the card.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                        cardHeight = height
                    }
                    .opacity(showsNeighbors || item.id == currentID ? 1 : 0)
                }
                footer
                    // The stack assumes that everything in it is as wide as what it has shown so far.
                    // Anything else moves the current card when others are added before it.
                    .frame(width: cardWidth, alignment: .leading)
                    .opacity(showsNeighbors ? 1 : 0)
            }
            .scrollTargetLayout()
            .frame(height: size.height)
        }
        .contentMargins(.horizontal, (size.width - cardWidth) / 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $currentID, anchor: .center)
        .scrollIndicators(.hidden)
        // A single card stays in place.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollClipDisabled()
        .contentShape(.rect)
        .onTapGesture(perform: close)
    }

    /// Stays opaque while zooming, unless there's nowhere to zoom to.
    private var carouselOpacity: Double {
        isZoomed || zoomFrame != nil ? 1 : 0
    }

    private func offset(from frame: CGRect) -> CGSize {
        guard let source = zoomFrame else { return .zero }
        return CGSize(width: source.midX - frame.midX, height: source.midY - frame.midY)
    }

    private func hideSource() {
        onHideSource(zoomFrame == nil ? nil : currentID)
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        currentFrame = currentID.flatMap(sourceFrame)
        hideSource()
        withAnimation(.easeOut(duration: 0.1)) {
            showsNeighbors = false
        }
        withAnimation(.smooth(duration: 0.35)) {
            isZoomed = false
        } completion: {
            onHideSource(nil)
            onClose()
        }
    }
}

/// Dims the screen behind a large card.
struct CardCarouselBackdrop: View {
    var body: some View {
        Color.black
            .opacity(0.6)
            .ignoresSafeArea()
    }
}

/// A large card whose details the user wants to open.
struct CardDetailsRequest: Identifiable {
    let id = UUID()
    let item: CardCarouselItem
    /// The card's image, if it has loaded.
    let image: Image?
    /// The frame of the large card's case in global coordinates.
    let frame: CGRect
    /// The scene that the card is in.
    let scene: UIWindowScene?
}

struct CardCarouselItem: Identifiable {
    let id: UUID
    let name: String
    let url: URL?
    /// A sharper version of the image at `url`.
    let largeURL: URL?
    var details: GradedCardDetails
    let summary: CardSummary
}

extension CardCarouselItem {
    /// Uses the printing's default finish and its own language for the ones that are `nil`.
    init(
        _ card: ScryfallClient.CardResult,
        finish: CardFinish? = nil,
        language: CardLanguage? = nil
    ) {
        self.init(
            id: card.id,
            name: card.printedName,
            url: card.images?.normal,
            largeURL: card.images?.large,
            details: GradedCardDetails(of: card, finish: finish, language: language),
            summary: CardSummary(of: card)
        )
    }
}
