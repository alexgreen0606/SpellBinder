import SwiftUI

/// A large card in its case, hovering over the dimmed screen. Tapping it turns it around, and pinching shows it up close.
/// Tapping anywhere else closes it, except on the buttons below the card, which do something else instead.
///
/// The card zooms out of its place on the presenting screen when the view appears, and back into it on close. So present
/// this view without an animation and over a clear background.
struct LargeCard: View {
    let item: LargeCardItem
    /// The card's image if it has already loaded, so the zoom never starts from a blank card.
    let image: Image?
    /// Whether to hide the buttons, because a `CardFlight` is taking over.
    let isHandingOver: Bool
    /// Whether the backdrop is here, and not already in that flight.
    let hasBackdrop: Bool
    /// Called when the user opens the card's details, which have to take the place of this view. There's no button for
    /// that if it's `nil`.
    let onOpenDetails: ((ExpandedCard) -> Void)?
    /// What else there are buttons for.
    let actions: LargeCardActions
    /// Called for the actions that open something in place of this view, with what opens it.
    let onReplace: (ExpandedCard, @escaping LargeCardActions.Opener) -> Void
    /// Finds where the card's case is on the presenting screen, in global coordinates. Only used right before zooming.
    /// Fades instead if it returns `nil`.
    let sourceFrame: () -> CGRect?
    /// Called with whether the presenting screen should hide its copy of the card.
    let onHideSource: (Bool) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    /// Where the card zooms from, then where it zooms to.
    @State private var currentFrame: CGRect?
    @State private var isZoomed = false
    /// The buttons stay hidden while the card zooms.
    @State private var showsButtons = false
    @State private var isClosing = false
    /// The card can cover the buttons while it's magnified, so they hide.
    @State private var magnifier = CardMagnifier()
    /// The height of the card's case, which depends on the size of its label's text.
    @State private var cardHeight: CGFloat = 0
    @State private var windowScene: UIWindowScene?
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    /// The image of the front, once it has loaded here.
    @State private var loadedImage: Image?
    /// The same for the back.
    @State private var loadedBackImage: Image?
    /// Whether the card is turned around, if it has the same back as most cards.
    @State private var showsUsualBack = false

    init(
        item: LargeCardItem,
        image: Image?,
        isHandingOver: Bool,
        hasBackdrop: Bool,
        onOpenDetails: ((ExpandedCard) -> Void)?,
        actions: LargeCardActions,
        onReplace: @escaping (ExpandedCard, @escaping LargeCardActions.Opener) -> Void,
        sourceFrame: @escaping () -> CGRect?,
        onHideSource: @escaping (Bool) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.item = item
        self.image = image
        self.isHandingOver = isHandingOver
        self.hasBackdrop = hasBackdrop
        self.onOpenDetails = onOpenDetails
        self.actions = actions
        self.onReplace = onReplace
        self.sourceFrame = sourceFrame
        self.onHideSource = onHideSource
        self.onClose = onClose
        _currentFrame = State(initialValue: sourceFrame())
    }

    private var buttonSize: CGFloat { 48 }
    /// The space between the card and the buttons.
    private var buttonSpacing: CGFloat { 20 }

    /// The place to zoom from or to, unless the view should fade instead.
    private var zoomFrame: CGRect? {
        reduceMotion ? nil : currentFrame
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            // The card stays in the center, so there has to be as much space above it as the buttons need below.
            let hasButtons = onOpenDetails != nil || !actions.isEmpty
            let buttonSpace = hasButtons ? buttonSize + buttonSpacing : 0
            let maxCardHeight = frame.height - 2 * buttonSpace
            // Leaves some space on each side.
            let cardWidth = max(1, min(
                frame.width - 48,
                LargeGradedCardMetrics.maxWidth(
                    forHeight: maxCardHeight,
                    labelLineCount: item.details.prices.count
                )
            ))

            card(width: cardWidth)
                .onTapGesture(perform: turnAround)
                .accessibilityHint("Turns the card around")
                .accessibilityAction(named: "Close", close)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .onTapGesture(perform: close)
                // Everywhere, so that there's room for both fingers around the card's corners.
                .magnifyGesture(magnifier, isEnabled: showsButtons && !isClosing && !isHandingOver)
                .scaleEffect(isZoomed ? 1 : (zoomFrame?.width ?? cardWidth) / cardWidth)
                .offset(isZoomed ? .zero : offset(from: frame))
                // Stays opaque while zooming, unless there's nowhere to zoom to.
                .opacity(isZoomed || zoomFrame != nil ? 1 : 0)
                // VoiceOver would start with the buttons otherwise.
                .accessibilitySortPriority(1)
            let cardFrame = CGRect(
                x: frame.midX - cardWidth / 2,
                y: frame.midY - cardHeight / 2,
                width: cardWidth,
                height: cardHeight
            )
            if showsButtons, !isClosing, !isHandingOver, !magnifier.isActive {
                buttons(cardFrame: cardFrame)
                    // Lines up with both edges of the card.
                    .frame(width: cardWidth)
                    .frame(maxWidth: .infinity)
                    .offset(y: (frame.height + cardHeight) / 2 + buttonSpacing)
                    // Any larger, and the icons wouldn't fit in the buttons.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .transition(.opacity)
            }
        }
        .background {
            LargeCardBackdrop()
                .opacity(isZoomed && hasBackdrop ? 1 : 0)
                .onTapGesture(perform: close)
        }
        .onWindowSceneChange { windowScene = $0 }
        .sensoryFeedback(.impact(weight: .light), trigger: isTurnedAround) { _, _ in !isClosing }
        // Otherwise each view inside would be modal, and the buttons would hide the card from VoiceOver.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear {
            hideSource()
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
                isZoomed = true
            } completion: {
                guard !isClosing else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    showsButtons = true
                }
            }
        }
    }

    private func card(width: CGFloat) -> some View {
        LargeGradedCard(
            details: item.details,
            width: width,
            smallWidth: zoomFrame?.width,
            isZoomed: isZoomed,
            isMagnified: magnifier.isActive
        ) {
            CardSidesView(
                name: item.name,
                url: item.url,
                largeURL: item.largeURL,
                back: item.back,
                showsUsualBack: showsUsualBack,
                preloadsBack: true,
                placeholder: image,
                onLoad: { loadedImage = $0 },
                onBackLoad: { loadedBackImage = $0 }
            )
            .magnified(by: magnifier)
        }
        // Any larger, and the label wouldn't fit above the card.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            cardHeight = height
        }
    }

    private var isTurnedAround: Bool {
        item.back == nil ? showsUsualBack : flippedCards?.contains(item.back) ?? false
    }

    /// Shows the other side. Cards with a picture of their own there stay turned around everywhere, but the rest only do
    /// while they're large.
    private func turnAround() {
        guard isZoomed, !isClosing, !isHandingOver, !magnifier.isActive else { return }
        withAnimation(.easeInOut(duration: 0.45)) {
            if let back = item.back {
                flippedCards?.flip(back, image: loadedBackImage)
            } else {
                showsUsualBack.toggle()
            }
        }
    }

    /// A star, or a chalice in the lists, that's filled while the card is a favorite.
    @ViewBuilder
    private var favoriteButton: some View {
        if let isFavorite = actions.isFavorite?(item.id) {
            let isOn = isFavorite.wrappedValue
            button(
                Text(actions.library.favoriteTitle(isFavorite: isOn)),
                image: actions.library.favoriteImage(isFavorite: isOn)
            ) {
                withAnimation {
                    isFavorite.wrappedValue.toggle()
                }
            }
            .contentTransition(.symbolEffect(.replace))
            .sensoryFeedback(.impact(weight: .light), trigger: isOn)
        }
    }

    /// The ones for looking at the card on the left, and for changing something on the right.
    private func buttons(cardFrame: CGRect) -> some View {
        let card = ExpandedCard(
            item: item,
            image: loadedImage ?? image,
            isFlipped: flippedCards?.contains(item.back) ?? false,
            backImage: loadedBackImage ?? flippedCards?.image(of: item.back),
            showsUsualBack: showsUsualBack,
            frame: cardFrame,
            scene: windowScene
        )
        return HStack(spacing: 12) {
            if let onOpenDetails {
                button("Card Details", systemImage: "info") {
                    onOpenDetails(card)
                }
            }
            Spacer()
            favoriteButton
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
        }
    }

    private func button(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        button(Text(title), image: Image(systemName: systemImage), action: action)
    }

    private func button(_ title: Text, image: Image, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { title } icon: { image }
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .circle)
    }

    private func offset(from frame: CGRect) -> CGSize {
        guard let source = zoomFrame else { return .zero }
        return CGSize(width: source.midX - frame.midX, height: source.midY - frame.midY)
    }

    private func hideSource() {
        onHideSource(zoomFrame != nil)
    }

    /// Fades out the card. The presenting screen keeps an empty space for it until it's deleted.
    private func delete(_ deletion: CollectionDeletion) {
        guard !isClosing else { return }
        isClosing = true
        currentFrame = nil
        onHideSource(true)
        withAnimation(.easeOut(duration: 0.25)) {
            showsButtons = false
            isZoomed = false
        } completion: {
            onClose()
            actions.onDelete(deletion)
        }
    }

    private func close() {
        guard !isClosing else { return }
        currentFrame = sourceFrame()
        hideSource()
        withAnimation(.easeOut(duration: 0.1)) {
            isClosing = true
            showsButtons = false
        }
        withAnimation(.smooth(duration: 0.35)) {
            isZoomed = false
            showsUsualBack = false
        } completion: {
            onHideSource(false)
            onClose()
        }
    }
}

/// What there are buttons for below a large card, besides its details. There's none for the ones that are `nil`.
struct LargeCardActions {
    /// Opens a sheet in place of a card. The sheet has to land the flight.
    typealias Opener = (ExpandedCard, CardFlight) -> Void

    /// Decides what favorites are called.
    var library = CardLibrary.collection
    /// Whether the card with an ID is a favorite, which its button toggles.
    var isFavorite: ((UUID) -> Binding<Bool>)?
    var onEdit: Opener?
    /// What to delete for the card with an ID, and what to ask before that.
    var deletion: ((UUID) -> CollectionDeletion?)?
    /// Called once the user has confirmed that and the large card is gone.
    var onDelete: (CollectionDeletion) -> Void = { _ in }

    var isEmpty: Bool { isFavorite == nil && onEdit == nil && deletion == nil }
}

/// Dims the screen behind a large card.
struct LargeCardBackdrop: View {
    var body: some View {
        Color.black
            .opacity(0.6)
            .ignoresSafeArea()
    }
}

/// A card on screen that something else is about to take the place of, like its details.
struct ExpandedCard: Identifiable {
    let id = UUID()
    let item: LargeCardItem
    /// The card's image, if it has loaded.
    let image: Image?
    /// Whether the back is showing, if that has a picture of its own.
    let isFlipped: Bool
    /// The image of the back, if it has loaded.
    let backImage: Image?
    /// Whether the back that most cards have is showing. The card turns around again on its way.
    var showsUsualBack = false
    /// Whether it stands for its variant in the place where it's going, and not for a copy.
    var landsAsVariant = false
    /// The frame of the card's case in global coordinates, or of the card itself if it isn't in one.
    let frame: CGRect
    /// The scene that the card is in.
    let scene: UIWindowScene?
}

struct LargeCardItem: Identifiable {
    var id: UUID
    let name: String
    let url: URL?
    /// A sharper version of the image at `url`.
    let largeURL: URL?
    /// `nil` if it's the same as on most cards.
    var back: CardBack?
    var details: GradedCardDetails
    /// What the label says where the card stands for its variant. The same as `details` if it already does.
    let variantDetails: GradedCardDetails
    let summary: CardSummary
    /// `nil` for the user's own cards, because the app doesn't store everything about them.
    var printing: ScryfallClient.CardResult?
}

extension LargeCardItem {
    /// Stands for the card's variant instead of a copy, and has the same ID as that.
    var asVariant: LargeCardItem {
        var variant = self
        variant.id = summary.printingID ?? id
        variant.details = variantDetails
        return variant
    }

    /// A copy with that finish and language, or the variant if there's no finish.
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
            details: finish.map {
                GradedCardDetails(copyOf: card, finish: $0, language: language ?? card.language)
            } ?? GradedCardDetails(variant: card),
            variantDetails: GradedCardDetails(variant: card),
            summary: CardSummary(of: card),
            printing: card
        )
    }
}
