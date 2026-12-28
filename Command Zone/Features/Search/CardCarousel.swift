import SwiftUI

/// A large card in its case, hovering over the dimmed screen, in a horizontal scroll with others. Tapping anywhere
/// closes it, except on the buttons below the card, which open something else instead.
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
    /// Whether to hide everything but the current card, because a `CardFlight` is taking over.
    let isHandingOver: Bool
    /// Called when the user opens a card's details, which have to take the place of this view. There's no button
    /// for that if it's `nil`.
    let onOpenDetails: ((ExpandedCard) -> Void)?
    /// What else there are buttons for.
    let actions: CardCarouselActions
    /// Called for the actions that open something in place of this view, with what opens it.
    let onReplace: (ExpandedCard, @escaping CardCarouselActions.Opener) -> Void
    /// Called with the ID of the card that the presenting screen should hide its copy of, if any.
    let onHideSource: (UUID?) -> Void
    let onClose: () -> Void
    /// Goes after the last card.
    @ViewBuilder let footer: Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    /// The card that `image` belongs to.
    @State private var firstID: UUID?
    /// Where the card zooms from, then where it zooms to.
    @State private var currentFrame: CGRect?
    @State private var isZoomed = false
    /// The other cards and the buttons stay hidden while the current card zooms.
    @State private var showsNeighbors = false
    @State private var isClosing = false
    /// The height of a card's case, which depends on the size of its label's text.
    @State private var cardHeight: CGFloat = 0
    @State private var windowScene: UIWindowScene?
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    /// The images that have loaded, by card ID.
    @State private var images: [UUID: Image] = [:]
    /// The same for the backs.
    @State private var backImages: [UUID: Image] = [:]

    init(
        items: [CardCarouselItem],
        currentID: Binding<UUID?>,
        image: Image?,
        isHandingOver: Bool = false,
        onOpenDetails: ((ExpandedCard) -> Void)? = nil,
        actions: CardCarouselActions = CardCarouselActions(),
        onReplace: @escaping (ExpandedCard, @escaping CardCarouselActions.Opener) -> Void = { _, _ in },
        sourceFrame: @escaping (UUID) -> CGRect?,
        onHideSource: @escaping (UUID?) -> Void,
        onClose: @escaping () -> Void,
        @ViewBuilder footer: () -> Footer
    ) {
        self.items = items
        _currentID = currentID
        self.image = image
        self.isHandingOver = isHandingOver
        self.onOpenDetails = onOpenDetails
        self.actions = actions
        self.onReplace = onReplace
        self.sourceFrame = sourceFrame
        self.onHideSource = onHideSource
        self.onClose = onClose
        self.footer = footer()
        _firstID = State(initialValue: currentID.wrappedValue)
        _currentFrame = State(initialValue: currentID.wrappedValue.flatMap(sourceFrame))
    }

    private var zoomDuration: Double { 0.4 }

    /// The space between two cards.
    private var cardSpacing: CGFloat { 12 }

    private var buttonSize: CGFloat { 48 }
    /// The space between a card and the buttons.
    private var buttonSpacing: CGFloat { 20 }

    /// The place to zoom from or to, unless the view should fade instead.
    private var zoomFrame: CGRect? {
        reduceMotion ? nil : currentFrame
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            // The card stays in the center, so there has to be as much space above it as the buttons need below.
            let hasButtons = onOpenDetails != nil || !actions.isEmpty || items.contains { $0.back != nil }
            let buttonSpace = hasButtons ? buttonSize + buttonSpacing : 0
            let maxCardHeight = frame.height - 2 * buttonSpace
            // Leaves a sliver of the neighboring cards visible on each side.
            let cardWidth = max(1, min(frame.width - 48, LargeGradedCardMetrics.maxWidth(forHeight: maxCardHeight)))

            carousel(cardWidth: cardWidth, size: frame.size)
                .scaleEffect(isZoomed ? 1 : (zoomFrame?.width ?? cardWidth) / cardWidth)
                .offset(isZoomed ? .zero : offset(from: frame))
                .opacity(carouselOpacity)
                // VoiceOver would start with the buttons otherwise.
                .accessibilitySortPriority(1)
            let cardFrame = CGRect(
                x: frame.midX - cardWidth / 2,
                y: frame.midY - cardHeight / 2,
                width: cardWidth,
                height: cardHeight
            )
            buttons(cardFrame: cardFrame)
                // Lines up with both edges of the card.
                .frame(width: cardWidth)
                .frame(maxWidth: .infinity)
                .offset(y: (frame.height + cardHeight) / 2 + buttonSpacing)
            flipButton
                .frame(width: cardWidth, alignment: .trailing)
                .frame(maxWidth: .infinity)
                .offset(y: (frame.height - cardHeight) / 2 - buttonSpacing - buttonSize)
        }
        .background {
            CardCarouselBackdrop()
                .opacity(isZoomed && !isHandingOver ? 1 : 0)
                .onTapGesture(perform: close)
        }
        .onWindowSceneChange { windowScene = $0 }
        // Otherwise each view inside would be modal, and the buttons would hide the cards from VoiceOver.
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

    /// The card in the center while it can have buttons, or `nil` while the footer is there instead.
    private var itemWithButtons: CardCarouselItem? {
        guard showsNeighbors, !isClosing, !isHandingOver else { return nil }
        return items.first { $0.id == currentID }
    }

    /// Turns the card in the center around, if there's something to see on its back.
    @ViewBuilder
    private var flipButton: some View {
        if let item = itemWithButtons, let back = item.back, let flippedCards {
            let isFlipped = flippedCards.contains(back)
            button(isFlipped ? "Show Front" : "Show Back", systemImage: "arrow.trianglehead.2.clockwise.rotate.90") {
                withAnimation(.easeInOut(duration: 0.45)) {
                    flippedCards.flip(back, image: backImages[item.id])
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .sensoryFeedback(.impact(weight: .light), trigger: isFlipped)
            .transition(.opacity)
        }
    }

    /// What can be done with the card in the center.
    @ViewBuilder
    private func buttons(cardFrame: CGRect) -> some View {
        if let item = itemWithButtons {
            let card = ExpandedCard(
                item: item,
                image: images[item.id] ?? (item.id == firstID ? image : nil),
                isFlipped: flippedCards?.contains(item.back) ?? false,
                backImage: backImages[item.id] ?? flippedCards?.image(of: item.back),
                frame: cardFrame,
                scene: windowScene
            )
            HStack(spacing: 12) {
                if let deletion = actions.deletion {
                    button("Remove", systemImage: "trash") {
                        self.deletion = deletion(item.id)
                        isConfirmingDeletion = true
                    }
                    .deleteConfirmation(self.deletion, isPresented: $isConfirmingDeletion, onConfirm: delete)
                }
                if let onEdit = actions.onEdit {
                    button("Edit", systemImage: "pencil") {
                        onReplace(card, onEdit)
                    }
                }
                if let onAdd = actions.onAdd {
                    button("Add to Collection", systemImage: "plus") {
                        onReplace(card, onAdd)
                    }
                }
                Spacer()
                if let onOpenDetails {
                    button("Card Details", systemImage: "info.circle") {
                        onOpenDetails(card)
                    }
                }
            }
            // Any larger, and the icons wouldn't fit in the buttons.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .transition(.opacity)
        }
    }

    private func button(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .circle)
    }

    private func carousel(cardWidth: CGFloat, size: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: cardSpacing) {
                ForEach(items) { item in
                    LargeGradedCard(
                        details: item.details,
                        width: cardWidth,
                        smallWidth: item.id == currentID ? zoomFrame?.width : nil,
                        isZoomed: isZoomed
                    ) {
                        CardSidesView(
                            name: item.name,
                            url: item.url,
                            largeURL: item.largeURL,
                            back: item.back,
                            preloadsBack: true,
                            // The first card reuses the image that's already on screen.
                            placeholder: item.id == firstID ? image : nil,
                            onLoad: { images[item.id] = $0 },
                            onBackLoad: { backImages[item.id] = $0 }
                        )
                    }
                    // Any larger, and the label wouldn't fit above the card.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                        cardHeight = height
                    }
                    .opacity(showsNeighbors && !isHandingOver || item.id == currentID ? 1 : 0)
                }
                footer
                    // The stack assumes that everything in it is as wide as what it has shown so far.
                    // Anything else moves the current card when others are added before it.
                    .frame(width: cardWidth, alignment: .leading)
                    .opacity(showsNeighbors && !isHandingOver ? 1 : 0)
            }
            .scrollTargetLayout()
            // Not content margins, because the scroll position sometimes adds those twice.
            .padding(.horizontal, (size.width - cardWidth) / 2)
            .frame(height: size.height)
        }
        .scrollTargetBehavior(CenteredCardScrollTargetBehavior(cardDistance: cardWidth + cardSpacing))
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

    /// Fades out the card. The presenting screen keeps an empty space for it until it's deleted.
    private func delete(_ deletion: CollectionDeletion) {
        guard !isClosing else { return }
        isClosing = true
        currentFrame = nil
        onHideSource(currentID)
        withAnimation(.easeOut(duration: 0.25)) {
            showsNeighbors = false
            isZoomed = false
        } completion: {
            onClose()
            actions.onDelete(deletion)
        }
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

/// Stops with a card in the center, in a stack with enough padding to center the first and the last one.
///
/// Like `viewAligned`, which would line up the cards with the edge of the padding instead.
private struct CenteredCardScrollTargetBehavior: ScrollTargetBehavior {
    /// From one card's center to the next.
    let cardDistance: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        var index = (target.rect.minX / cardDistance).rounded()
        // Each swipe only goes to the next card, unless there's space for several on screen.
        if context.velocity.dx != 0, context.horizontalSizeClass == .compact {
            let startIndex = (context.originalTarget.rect.minX / cardDistance).rounded()
            index = min(max(index, startIndex - 1), startIndex + 1)
        }
        target.rect.origin.x = index * cardDistance
    }
}

/// What there are buttons for below a large card, besides its details. There's none for the ones that are `nil`.
struct CardCarouselActions {
    /// Opens a sheet in place of the large card. The sheet has to land the flight.
    typealias Opener = (ExpandedCard, CardFlight) -> Void

    var onAdd: Opener?
    var onEdit: Opener?
    /// What to delete for the card with an ID, and what to ask before that.
    var deletion: ((UUID) -> CollectionDeletion?)?
    /// Called once the user has confirmed that and the large card is gone.
    var onDelete: (CollectionDeletion) -> Void = { _ in }

    var isEmpty: Bool { onAdd == nil && onEdit == nil && deletion == nil }
}

/// Dims the screen behind a large card.
struct CardCarouselBackdrop: View {
    var body: some View {
        Color.black
            .opacity(0.6)
            .ignoresSafeArea()
    }
}

/// A large card that something else is about to take the place of, like its details.
struct ExpandedCard: Identifiable {
    let id = UUID()
    let item: CardCarouselItem
    /// The card's image, if it has loaded.
    let image: Image?
    /// Whether the back is showing.
    let isFlipped: Bool
    /// The image of the back, if there is one and it has loaded.
    let backImage: Image?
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
    /// `nil` if it's the same as on most cards.
    var back: CardBack?
    var details: GradedCardDetails
    let summary: CardSummary
    /// Which column of a grid the card is in, starting with 0. `nil` if it isn't in a grid.
    var column: Int?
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
            back: card.back,
            details: GradedCardDetails(of: card, finish: finish, language: language),
            summary: CardSummary(of: card)
        )
    }
}
