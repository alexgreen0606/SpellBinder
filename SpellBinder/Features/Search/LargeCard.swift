import SwiftUI
import SwiftUIIntrospect

/// A large card in its case, hovering over the dimmed screen, with others on either side to swipe to. Tapping it turns it
/// around, and pinching shows it up close. Tapping anywhere else closes it, except on the buttons below the card, which do
/// something else instead. They stay where they are while the cards scroll, and are for the one in the center.
///
/// The card zooms out of its place on the presenting screen when the view appears, and the one that's in the center by then
/// zooms back into its own on close. So present this view without an animation and over a clear background.
struct LargeCard: View {
    /// What the scroll view does. Never updates the whole view, because that would drop frames in the middle of a swipe.
    @Observable
    fileprivate final class ScrollState {
        /// The card that's closest to the center, even while scrolling.
        var centeredID: UUID
        @ObservationIgnored weak var scrollView: UIScrollView?
        @ObservationIgnored var isScrolling = false
        /// What to do once a card is in the center.
        @ObservationIgnored var pendingAction: (() -> Void)?

        init(centeredID: UUID) {
            self.centeredID = centeredID
        }
    }

    /// The images of the cards near the one in the center, by card ID. Only used when something else needs them, so they
    /// never update the view.
    private final class LoadedImages {
        /// How many cards on each side of the one in the center to keep them for.
        private static let range = 5

        var fronts: [UUID: Image] = [:]
        var backs: [UUID: Image] = [:]

        /// Forgets the ones that are far away, because there's no limit to how many cards there are.
        func keep(near index: Int, of pages: [LargeCardPages.Page]) {
            let range = max(0, index - Self.range)..<min(pages.count, index + Self.range + 1)
            let ids = Set(pages[range].map(\.id))
            fronts = fronts.filter { ids.contains($0.key) }
            backs = backs.filter { ids.contains($0.key) }
        }
    }

    let pages: LargeCardPages
    /// Whether to hide everything but the card in the center, because a `CardFlight` is taking over.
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
    /// Finds where a card's case is on the presenting screen, or would be past its edge, in global coordinates. Only used
    /// right before zooming. Fades instead if it returns `nil`.
    let sourceFrame: (UUID) -> CGRect?
    /// Called with the ID of the card that the presenting screen should hide its copy of, if any. Only hides one while the card
    /// zooms back into its place.
    let onHideSource: (UUID?) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    /// The card in the center. While scrolling, it's the one that was there before.
    @State private var currentID: UUID
    /// Where the card zooms from, then where it zooms to.
    @State private var currentFrame: CGRect?
    @State private var isZoomed = false
    /// The buttons and the other cards stay hidden while the one in the center zooms.
    @State private var showsSurroundings = false
    @State private var isClosing = false
    @State private var scroll: ScrollState
    /// The card can cover the buttons while it's magnified, so they hide.
    @State private var magnifier = CardMagnifier()
    /// The height of the card's case, which depends on the size of its label's text.
    @State private var cardHeight: CGFloat = 0
    @State private var windowScene: UIWindowScene?
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    @State private var images: LoadedImages
    /// The cards that are turned around, if they have the same back as most cards.
    @State private var usualBackIDs: Set<UUID> = []
    /// How often the user turned a card around.
    @State private var turnCount = 0
    /// How often the user changed whether a card is a favorite.
    @State private var favoriteCount = 0

    /// - Parameters:
    ///   - firstID: The card to start with.
    ///   - image: That card's image if it has already loaded, so the zoom never starts from a blank card.
    init(
        pages: LargeCardPages,
        firstID: UUID,
        image: Image?,
        isHandingOver: Bool,
        hasBackdrop: Bool,
        onOpenDetails: ((ExpandedCard) -> Void)?,
        actions: LargeCardActions,
        onReplace: @escaping (ExpandedCard, @escaping LargeCardActions.Opener) -> Void,
        sourceFrame: @escaping (UUID) -> CGRect?,
        onHideSource: @escaping (UUID?) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.pages = pages
        self.isHandingOver = isHandingOver
        self.hasBackdrop = hasBackdrop
        self.onOpenDetails = onOpenDetails
        self.actions = actions
        self.onReplace = onReplace
        self.sourceFrame = sourceFrame
        self.onHideSource = onHideSource
        self.onClose = onClose
        let images = LoadedImages()
        images.fronts[firstID] = image
        _images = State(initialValue: images)
        _currentID = State(initialValue: firstID)
        _scroll = State(initialValue: ScrollState(centeredID: firstID))
        _currentFrame = State(initialValue: sourceFrame(firstID))
    }

    /// How long the card takes to zoom out of its place.
    private var zoomDuration: Double { 0.4 }

    /// The space between two cards.
    private var cardSpacing: CGFloat { 12 }

    private var buttonSize: CGFloat { LargeCardButton.size }
    /// The space between the card and the buttons.
    private var buttonSpacing: CGFloat { 20 }

    /// The place to zoom from or to, unless the view should fade instead.
    private var zoomFrame: CGRect? {
        reduceMotion ? nil : currentFrame
    }

    var body: some View {
        if pages.contains(currentID), let item = pages.item(currentID) {
            content(for: item)
        } else {
            // It was deleted in the meantime, like on another device.
            Color.clear
                .onAppear {
                    onHideSource(nil)
                    onClose()
                }
        }
    }

    /// - Parameter item: The card in the center.
    private func content(for item: LargeCardItem) -> some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            // The card stays in the center, so there has to be as much space above it as the buttons need below.
            let hasButtons = onOpenDetails != nil || !actions.isEmpty
            let buttonSpace = hasButtons ? buttonSize + buttonSpacing : 0
            let maxCardHeight = frame.height - 2 * buttonSpace
            // Leaves a sliver of the cards on each side visible.
            let cardWidth = max(1, min(
                frame.width - 48,
                LargeGradedCardMetrics.maxWidth(
                    forHeight: maxCardHeight,
                    labelLineCount: pages.labelLineCount ?? item.details.prices.count
                )
            ))

            cards(width: cardWidth, size: frame.size)
                .contentShape(.rect)
                .onTapGesture(perform: close)
                // Everywhere, so that there's room for both fingers around the card's corners.
                .magnifyGesture(
                    magnifier,
                    cardID: { [scroll] in scroll.centeredID },
                    isEnabled: showsSurroundings && !isClosing && !isHandingOver
                )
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
            if showsSurroundings, !isClosing, !isHandingOver, !magnifier.isActive {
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
        .sensoryFeedback(.impact(weight: .light), trigger: turnCount)
        .sensoryFeedback(.impact(weight: .light), trigger: favoriteCount)
        // Otherwise each view inside would be modal, and the buttons would hide the card from VoiceOver.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear {
            withAnimation(.spring(duration: zoomDuration, bounce: 0.15)) {
                isZoomed = true
            }
        }
        .task {
            // The animation's completion can come much later, if the first card isn't near the start of a long stack.
            try? await Task.sleep(for: .seconds(zoomDuration))
            guard !Task.isCancelled, !isClosing else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                showsSurroundings = true
            }
        }
    }

    /// Every card in a row, with the current one in the center.
    private func cards(width: CGFloat, size: CGSize) -> some View {
        let cardDistance = width + cardSpacing
        let index = pages.index(of: currentID) ?? 0
        return ScrollView(.horizontal) {
            LazyHStack(spacing: cardSpacing) {
                ForEach(pages.pages) { page in
                    // Always a single view, or the stack would have to make all of them to know how many there are.
                    ZStack {
                        if let item = pages.item(page.id) {
                            card(item, id: page.id, width: width)
                        }
                    }
                    // All the same, so that each card's position is known.
                    .frame(width: width)
                    .opacity(page.id == currentID || (showsSurroundings && !isHandingOver) ? 1 : 0)
                    // It covers the others while it's magnified.
                    .zIndex(page.id == currentID ? 1 : 0)
                }
            }
            .padding(.horizontal, (size.width - width) / 2)
            .frame(height: size.height)
        }
        .scrollTargetBehavior(CenteredCardScrollTargetBehavior(cardDistance: cardDistance))
        // Not a scroll position with the card's ID, because that's sometimes off by the padding after an update.
        .defaultScrollAnchor(
            UnitPoint(x: CGFloat(index) / CGFloat(max(pages.pages.count - 1, 1)), y: 0.5),
            for: .initialOffset
        )
        .scrollIndicators(.hidden)
        // A single card stays in place.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollClipDisabled()
        .scrollDisabled(!showsSurroundings || isClosing || isHandingOver)
        .introspect(.scrollView, on: .iOS(.v27)) { scrollView in
            // Another finger wouldn't magnify the card anymore, so it shouldn't scroll either.
            scrollView.panGestureRecognizer.maximumNumberOfTouches = 1
            // The usual one takes almost a second to get to the next card.
            scrollView.decelerationRate = .fast
            scroll.scrollView = scrollView
        }
        .onScrollGeometryChange(for: Int.self) { geometry in
            Int((geometry.contentOffset.x / cardDistance).rounded())
        } action: { _, index in
            // It can bounce past the last one.
            guard pages.pages.indices.contains(index) else { return }
            scroll.centeredID = pages.pages[index].id
        }
        .onChange(of: index) {
            // Keeps the card in the center if others appear or disappear before it. After swiping to it, it already is.
            guard let scrollView = scroll.scrollView, !scroll.isScrolling else { return }
            let offset = CGFloat(index) * cardDistance
            if abs(scrollView.contentOffset.x - offset) > 1 {
                scrollView.contentOffset.x = offset
            }
        }
        .onScrollPhaseChange { _, phase in
            scroll.isScrolling = phase != .idle
            switch phase {
            case .idle: didSettle()
            // The user would rather keep swiping.
            case .interacting: scroll.pendingAction = nil
            default: break
            }
        }
    }

    private func card(_ item: LargeCardItem, id: UUID, width: CGFloat) -> some View {
        let isCurrent = id == currentID
        return LargeGradedCard(
            details: item.details,
            labelLineCount: pages.labelLineCount,
            width: width,
            smallWidth: isCurrent ? zoomFrame?.width : nil,
            // The others only fade.
            isZoomed: isZoomed || !isCurrent,
            isMagnified: isCurrent && magnifier.isActive
        ) {
            CardSidesView(
                name: item.name,
                url: item.url,
                largeURL: item.largeURL,
                back: item.back,
                showsUsualBack: usualBackIDs.contains(id),
                preloadsBack: true,
                placeholder: images.fronts[id],
                onLoad: { images.fronts[id] = $0 },
                onBackLoad: { images.backs[id] = $0 }
            )
            .magnified(by: magnifier, cardID: id)
        }
        // Any larger, and the label wouldn't fit above the card.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            if id == currentID {
                cardHeight = height
            }
        }
        .onTapGesture {
            if id == scroll.centeredID {
                whenSettled {
                    turnAround(item)
                }
            } else {
                close()
            }
        }
        .accessibilityHint(isCurrent ? "Turns the card around" : "")
        .accessibilityAction(named: "Close", close)
    }

    /// Does something once a card is in the center, which takes a moment after swiping. Right away if it already is.
    private func whenSettled(_ action: @escaping () -> Void) {
        if scroll.isScrolling {
            scroll.pendingAction = action
        } else {
            action()
        }
    }

    private func didSettle() {
        guard !isClosing, !isHandingOver else { return }
        if currentID != scroll.centeredID {
            currentID = scroll.centeredID
        }
        if let index = pages.index(of: currentID) {
            images.keep(near: index, of: pages.pages)
        }
        let action = scroll.pendingAction
        scroll.pendingAction = nil
        action?()
    }

    /// Shows the other side. Cards with a picture of their own there stay turned around everywhere, but the rest only do
    /// while they're large.
    private func turnAround(_ item: LargeCardItem) {
        guard isZoomed, !isClosing, !isHandingOver, !magnifier.isActive else { return }
        turnCount += 1
        withAnimation(.easeInOut(duration: 0.45)) {
            if let back = item.back {
                flippedCards?.flip(back, image: images.backs[currentID])
            } else {
                usualBackIDs.formSymmetricDifference([currentID])
            }
        }
    }

    /// For the card that's closest to the center, even while scrolling.
    @ViewBuilder
    private var favoriteButton: some View {
        if let setFavorite = actions.setFavorite {
            FavoriteButton(scroll: scroll, library: actions.library, isFavorite: pages.isFavorite) { id, isFavorite in
                // Not whenever it changes, because that also happens when swiping to another card.
                favoriteCount += 1
                withAnimation {
                    setFavorite(id, isFavorite)
                }
            }
        }
    }

    /// The one for looking at the card on the left, and the ones for changing something together on the right.
    private func buttons(cardFrame: CGRect) -> some View {
        HStack(spacing: 12) {
            if let onOpenDetails {
                button("Card Details", systemImage: "info") {
                    whenSettled {
                        expandedCard(frame: cardFrame).map(onOpenDetails)
                    }
                }
                .glassBackground(in: .circle)
            }
            Spacer()
            if !actions.isEmpty {
                HStack(spacing: 0) {
                    deleteButton
                    favoriteButton
                    editButton(cardFrame: cardFrame)
                    addButton(cardFrame: cardFrame)
                }
                .glassBackground(in: .capsule)
            }
        }
    }

    @ViewBuilder
    private var deleteButton: some View {
        if let deletion = actions.deletion {
            button("Remove", systemImage: "trash") {
                whenSettled {
                    self.deletion = deletion(currentID)
                    isConfirmingDeletion = true
                }
            }
            .deleteConfirmation(self.deletion, isPresented: $isConfirmingDeletion, onConfirm: delete)
        }
    }

    @ViewBuilder
    private func editButton(cardFrame: CGRect) -> some View {
        if let onEdit = actions.onEdit {
            button("Edit", systemImage: "pencil") {
                whenSettled {
                    if let card = expandedCard(frame: cardFrame) {
                        onReplace(card, onEdit)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func addButton(cardFrame: CGRect) -> some View {
        if let onAdd = actions.onAdd {
            button("Add Card", systemImage: "plus") {
                whenSettled {
                    if var card = expandedCard(frame: cardFrame) {
                        // The sheet has all of the card's variants.
                        card.landsAsVariant = true
                        onReplace(card, onAdd)
                    }
                }
            }
        }
    }

    /// The card in the center, for something that takes its place.
    private func expandedCard(frame: CGRect) -> ExpandedCard? {
        guard !isClosing, !isHandingOver, let item = pages.item(currentID) else { return nil }
        return ExpandedCard(
            item: item,
            image: images.fronts[currentID],
            isFlipped: flippedCards?.contains(item.back) ?? false,
            backImage: images.backs[currentID] ?? flippedCards?.image(of: item.back),
            showsUsualBack: usualBackIDs.contains(currentID),
            labelLineCount: pages.labelLineCount,
            frame: frame,
            scene: windowScene
        )
    }

    private func button(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        LargeCardButton(title: Text(title), image: Image(systemName: systemImage), action: action)
    }

    private func offset(from frame: CGRect) -> CGSize {
        guard let source = zoomFrame else { return .zero }
        return CGSize(width: source.midX - frame.midX, height: source.midY - frame.midY)
    }

    /// Fades out the card. The presenting screen has an empty space for it until it's deleted.
    private func delete(_ deletion: CollectionDeletion) {
        guard !isClosing else { return }
        isClosing = true
        currentFrame = nil
        onHideSource(currentID)
        withAnimation(.easeOut(duration: 0.25)) {
            showsSurroundings = false
            isZoomed = false
        } completion: {
            onClose()
            actions.onDelete(deletion)
        }
    }

    private func close() {
        whenSettled(zoomBack)
    }

    /// The card's place can be past the edge of the screen, if the user has swiped far enough.
    private func zoomBack() {
        guard !isClosing, !isHandingOver else { return }
        currentFrame = sourceFrame(currentID)
        onHideSource(zoomFrame == nil ? nil : currentID)
        withAnimation(.easeOut(duration: 0.1)) {
            isClosing = true
            showsSurroundings = false
        }
        withAnimation(.smooth(duration: 0.35)) {
            isZoomed = false
            usualBackIDs = []
        } completion: {
            onHideSource(nil)
            onClose()
        }
    }
}

/// A star, or a chalice in the lists, that's filled while the card is a favorite. On its own, so that only this updates while
/// scrolling.
private struct FavoriteButton: View {
    let scroll: LargeCard.ScrollState
    let library: CardLibrary
    let isFavorite: (UUID) -> Bool
    let onChange: (UUID, Bool) -> Void

    var body: some View {
        let id = scroll.centeredID
        let isOn = isFavorite(id)
        LargeCardButton(
            title: Text(library.favoriteTitle(isFavorite: isOn)),
            image: library.favoriteImage(isFavorite: isOn)
        ) {
            onChange(id, !isOn)
        }
        .contentTransition(.symbolEffect(.replace))
    }
}

/// A button below a large card, without its glass.
private struct LargeCardButton: View {
    static let size: CGFloat = 48

    let title: Text
    let image: Image
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { title } icon: { image }
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: Self.size, height: Self.size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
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

/// The cards that the user can swipe through while one of them is large.
struct LargeCardPages {
    struct Page: Identifiable {
        /// The card's ID.
        let id: UUID
        /// Which column of a grid the card is in, starting with 0. `nil` if all of them are in a single row instead.
        var column: Int?
    }

    /// In the same order as on the presenting screen.
    let pages: [Page]
    /// The most prices that any of them has, if that's not the same for all of them. They all get that much room, so that
    /// they're equally tall.
    var labelLineCount: Int?
    /// Whether a card is a favorite. Called in the middle of a swipe, so this has to be fast.
    var isFavorite: (UUID) -> Bool = { _ in false }
    /// Finds a card by its ID. Returns `nil` if it's gone. Only called for the cards near the one in the center.
    let item: (UUID) -> LargeCardItem?

    func index(of cardID: UUID) -> Int? {
        pages.firstIndex { $0.id == cardID }
    }

    func contains(_ cardID: UUID) -> Bool { index(of: cardID) != nil }
}

/// What there are buttons for below a large card, besides its details. There's none for the ones that are `nil`.
struct LargeCardActions {
    /// Opens a sheet in place of a card. The sheet has to land the flight.
    typealias Opener = (ExpandedCard, CardFlight) -> Void

    /// Decides what favorites are called.
    var library = CardLibrary.collection
    /// Makes the card with an ID a favorite, or not.
    var setFavorite: ((UUID, Bool) -> Void)?
    var onEdit: Opener?
    var onAdd: Opener?
    /// What to delete for the card with an ID, and what to ask before that.
    var deletion: ((UUID) -> CollectionDeletion?)?
    /// Called once the user has confirmed that and the large card is gone.
    var onDelete: (CollectionDeletion) -> Void = { _ in }

    var isEmpty: Bool { setFavorite == nil && onEdit == nil && onAdd == nil && deletion == nil }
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
    /// The same as for a `LargeGradedCard`.
    var labelLineCount: Int?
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
