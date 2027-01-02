import SwiftUI

/// Shows a card large, over the whole screen, with the cards around it to swipe to, or its details in a sheet. The details, or
/// a sheet to edit the card, can also take the place of the large card.
@Observable
final class CardPresenter {
    struct Presentation: Identifiable {
        let id = UUID()
        /// The card to start with.
        let cardID: UUID
        /// That card's image, if it has loaded.
        let image: Image?
    }

    /// A view that shows a card in its case.
    fileprivate struct Source {
        let viewID: UUID
        /// In global coordinates.
        let frame: CGRect
    }

    /// A card on its way to its `cardSource` from somewhere else.
    private struct Arrival {
        let cardID: UUID
        let flight: CardFlight
    }

    /// Whether the large card has a button for its details.
    let showsDetailsButton: Bool
    /// Whether the details have a button to add the card to something.
    fileprivate let allowsAdding: Bool
    fileprivate(set) var presentation: Presentation?
    fileprivate var details: ExpandedCard?
    var isShowingDetails: Bool { details != nil }
    /// Closes the details along with the screen that opened them, to show something else. Without this, just the details close.
    @ObservationIgnored var onLeaveDetails: (() -> Void)?
    /// Opens the sheet that takes the large card's place, as soon as that's gone.
    ///
    /// The sheet can't open over it instead. SwiftUI sometimes makes a full-screen cover again when a sheet opens
    /// over it, which closes the sheet.
    @ObservationIgnored private var openReplacement: (() -> Void)?
    /// Whether the buttons around the large card fade out, because `flight` is taking over.
    fileprivate private(set) var isHandingOver = false
    /// Whether the backdrop is behind the large card, and not behind its copy in `flight`.
    fileprivate private(set) var hasBackdrop = true
    /// Takes the card to its place in a sheet.
    fileprivate let flight = CardFlight()
    /// The card that's hidden, because a copy of it is on its way to a sheet or back into its place.
    fileprivate var hiddenCardID: UUID?
    /// The latest one. Its place stays empty until it's there.
    private var arrival: Arrival?
    /// Where the cards are, by card ID. Not observed, because they're only needed when zooming.
    @ObservationIgnored private var sources: [UUID: Source] = [:]
    /// The scene that the cards are in.
    @ObservationIgnored fileprivate weak var windowScene: UIWindowScene?
    @ObservationIgnored fileprivate var flippedCards: FlippedCards?

    init(showsDetailsButton: Bool = true, allowsAdding: Bool = true) {
        self.showsDetailsButton = showsDetailsButton
        self.allowsAdding = allowsAdding
    }

    /// Shows the card large.
    func open(_ cardID: UUID, image: Image?) {
        // The large card animates itself.
        withTransaction(\.disablesAnimations, true) {
            presentation = Presentation(cardID: cardID, image: image)
        }
    }

    /// Opens a card's details without showing it large first. `label` is what its `cardSource` says if that's a
    /// `GradedCard`, or `nil` if it's just the card itself.
    func openDetails(of item: LargeCardItem, image: Image?, label: GradedCardDetails?) {
        fly(item, image: image, label: label) { [weak self] card, _ in
            self?.details = card
        }
    }

    /// Opens the details of a card that the camera sees. See `fly` for what everything is.
    func openDetails(of item: LargeCardItem, image: Image?, picture: Image, frame: CGRect, angle: Angle) {
        fly(item, image: image, picture: picture, frame: frame, angle: angle) { [weak self] card, _ in
            self?.details = card
        }
    }

    /// Moves a card that the camera sees into the sheet that `open` opens. The sheet has to tell the flight where to land, and
    /// show the item's own label there.
    ///
    /// `picture` shows the card upright, `frame` is where it is without the `angle` that it's turned by, in global
    /// coordinates. Only opens the sheet if the user prefers less motion or the card isn't on screen.
    func fly(
        _ item: LargeCardItem,
        image: Image?,
        picture: Image,
        frame: CGRect,
        angle: Angle,
        open: @escaping LargeCardActions.Opener
    ) {
        guard !flight.isFlying else { return }
        let card = ExpandedCard(
            item: item,
            image: image ?? picture,
            isFlipped: flippedCards?.contains(item.back) ?? false,
            backImage: flippedCards?.image(of: item.back),
            frame: frame,
            scene: windowScene
        )
        guard windowScene != nil, !frame.isEmpty, !UIAccessibility.isReduceMotionEnabled else {
            open(card, flight)
            return
        }
        flight.start(card, from: .camera(picture: picture, angle: angle))
        Task {
            try? await Task.sleep(for: .seconds(CardFlight.gridHandoverDuration))
            open(card, flight)
        }
    }

    /// Moves a card from its `cardSource` into the sheet that `open` opens. The sheet has to tell the flight where to land, and
    /// the card has to stand for its variant there.
    ///
    /// Only opens the sheet if the user prefers less motion or the card isn't on screen.
    func fly(
        _ item: LargeCardItem,
        image: Image?,
        label: GradedCardDetails?,
        open: @escaping LargeCardActions.Opener
    ) {
        // It was tapped twice.
        guard !flight.isFlying else { return }
        let frame = sources[item.id]?.frame
        let card = ExpandedCard(
            item: item,
            image: image,
            isFlipped: flippedCards?.contains(item.back) ?? false,
            backImage: flippedCards?.image(of: item.back),
            frame: frame ?? .zero,
            scene: windowScene
        )
        guard frame != nil, windowScene != nil, !UIAccessibility.isReduceMotionEnabled else {
            open(card, flight)
            return
        }

        flight.start(card, from: .grid(label: label), fadesIn: true)
        Task {
            try? await Task.sleep(for: .seconds(CardFlight.gridHandoverDuration))
            open(card, flight)
            await flight.waitUntilVisible()
            hiddenCardID = item.id
            await showHiddenCardBehindSheet()
        }
    }

    /// Brings the card in a flight from somewhere else to its `cardSource`, where its label is `label`. Use `waitForSource`
    /// first.
    func receive(_ flight: CardFlight, for cardID: UUID, label: GradedCardDetails) {
        guard let frame = sources[cardID]?.frame else {
            flight.end()
            return
        }
        arrival = Arrival(cardID: cardID, flight: flight)
        flight.land(at: frame, label: label)
    }

    /// Waits until a card's `cardSource` is in its place, like after scrolling to it. Returns whether it's there.
    func waitForSource(of cardID: UUID) async -> Bool {
        var lastFrame: CGRect?
        // Gives up after a while, in case it never appears.
        for _ in 0..<15 where !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
            let frame = sources[cardID]?.frame
            if frame != nil, frame == lastFrame { return true }
            lastFrame = frame
        }
        return lastFrame != nil
    }

    fileprivate func isHidden(_ cardID: UUID) -> Bool {
        if hiddenCardID == cardID { return true }
        guard let arrival, arrival.cardID == cardID else { return false }
        return arrival.flight.isFlying
    }

    /// Where a card's `cardSource` is in global coordinates, if it's there.
    func sourceFrame(of cardID: UUID) -> CGRect? { sources[cardID]?.frame }

    /// The same for any of `pages`. Lists only have views for the cards near the screen, so it's just past the edge of `screen` for
    /// any other one: in the same column of the grid, or further along the row.
    fileprivate func sourceFrame(of cardID: UUID, in pages: [LargeCardPages.Page], screen: CGRect) -> CGRect? {
        if let source = sources[cardID] { return source.frame }
        guard let index = pages.firstIndex(where: { $0.id == cardID }) else { return nil }
        let column = pages[index].column
        let visibleCards = pages.enumerated().compactMap { index, page in
            sources[page.id].map { (index: index, column: page.column, frame: $0.frame) }
        }
        // The nearest one in the same column, or in any if there's none.
        let neighbor = visibleCards.min { first, second in
            let isInColumn = (first.column == column, second.column == column)
            guard isInColumn.0 == isInColumn.1 else { return isInColumn.0 }
            return abs(first.index - index) < abs(second.index - index)
        }
        guard let neighbor else { return nil }

        // Leaves enough space for the shadow.
        let margin: CGFloat = 20
        let isBefore = index < neighbor.index
        var frame = neighbor.frame
        if column == nil {
            frame.origin.x = isBefore ? screen.minX - frame.width - margin : screen.maxX + margin
        } else {
            frame.origin.y = isBefore ? screen.minY - frame.height - margin : screen.maxY + margin
        }
        return frame
    }

    fileprivate func addSource(_ source: Source, for cardID: UUID) {
        sources[cardID] = source
        if let arrival, arrival.cardID == cardID {
            // Its place moved while the card is on its way.
            arrival.flight.land(at: source.frame)
        }
    }

    /// Does nothing if the card already has a new view, like if it moved to another row.
    fileprivate func removeSource(withViewID viewID: UUID, for cardID: UUID) {
        if sources[cardID]?.viewID == viewID {
            sources[cardID] = nil
        }
    }

    fileprivate func close() {
        withTransaction(\.disablesAnimations, true) {
            presentation = nil
        }
    }

    /// Replaces the large card with its details.
    fileprivate func openDetails(of card: ExpandedCard, reduceMotion: Bool) {
        var card = card
        card.landsAsVariant = true
        replace(card, reduceMotion: reduceMotion) { [weak self, card] in
            self?.details = card
        }
    }

    /// Replaces the large card with the sheet that `open` opens. The sheet has to tell `flight` where to land.
    fileprivate func replace(_ card: ExpandedCard, reduceMotion: Bool, open: @escaping () -> Void) {
        guard openReplacement == nil else { return }
        openReplacement = open
        guard !reduceMotion else {
            close()
            return
        }

        flight.start(card)
        withAnimation(.linear(duration: CardFlight.handoverDuration)) {
            isHandingOver = true
        }
        Task {
            try? await Task.sleep(for: .seconds(CardFlight.handoverDuration))
            // Both at once and without fading, or the screen would get lighter or darker for a moment.
            flight.takeOverBackdrop()
            hasBackdrop = false
            // The two are in different windows, which don't always update in the same frame.
            try? await Task.sleep(for: .milliseconds(30))
            close()
        }
    }

    /// Puts the hidden card back once the sheet covers it. Any earlier, and it would appear in its place while the copy
    /// is still on its way to the sheet.
    private func showHiddenCardBehindSheet() async {
        let cardID = hiddenCardID
        await flight.waitUntilEnd()
        // The sheet can take a little longer than the card.
        try? await Task.sleep(for: .seconds(0.3))
        // Another card may be large by now.
        if presentation == nil, hiddenCardID == cardID {
            hiddenCardID = nil
        }
    }

    fileprivate func didClose() {
        isHandingOver = false
        hasBackdrop = true
        openReplacement?()
        openReplacement = nil
    }
}

extension View {
    /// Lets `presenter` show any of `pages` large, and the user swipe from one to the next. Their views have to use
    /// `cardSource`.
    ///
    /// The large card has a button for each of the `actions`.
    func largeCard(
        _ presenter: CardPresenter,
        actions: LargeCardActions = LargeCardActions(),
        pages: @escaping () -> LargeCardPages
    ) -> some View {
        modifier(LargeCardPresentation(presenter: presenter, actions: actions) { _ in pages() })
    }

    /// Lets `presenter` show a single card large, without any others to swipe to. `item` returns `nil` if it's gone.
    func largeCard(_ presenter: CardPresenter, item: @escaping () -> LargeCardItem?) -> some View {
        modifier(
            LargeCardPresentation(presenter: presenter, actions: LargeCardActions()) { cardID in
                LargeCardPages(pages: [LargeCardPages.Page(id: cardID)]) { _ in item() }
            }
        )
    }

    /// Lets `presenter` open the details of cards. Their views have to use `cardSource`. Already part of `largeCard`.
    func cardDetails(_ presenter: CardPresenter) -> some View {
        modifier(CardDetailsPresentation(presenter: presenter))
    }

    /// Marks the view that a card zooms or flies out of. Has to be a `GradedCard` for `largeCard`. Does nothing outside of
    /// that and `cardDetails`.
    func cardSource(_ cardID: UUID) -> some View {
        modifier(CardSource(cardID: cardID))
    }
}

private struct LargeCardPresentation: ViewModifier {
    @Bindable var presenter: CardPresenter
    let actions: LargeCardActions
    /// Gets the card that was opened.
    let pages: (UUID) -> LargeCardPages

    func body(content: Content) -> some View {
        content
            // Unlike an overlay, a clear cover also sits above the tab bar.
            .fullScreenCover(item: $presenter.presentation, onDismiss: presenter.didClose) { presentation in
                PresentedLargeCard(
                    presenter: presenter,
                    presentation: presentation,
                    actions: actions,
                    pages: pages
                )
                .presentationBackground(.clear)
            }
            .cardDetails(presenter)
    }
}

private struct CardDetailsPresentation: ViewModifier {
    @Bindable var presenter: CardPresenter

    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            .onWindowSceneChange { scene in
                presenter.windowScene = scene
                presenter.flippedCards = flippedCards
            }
            .sheet(item: $presenter.details, onDismiss: presenter.flight.end) { details in
                CardDetailsView(
                    item: details.item,
                    image: details.image,
                    flight: presenter.flight,
                    allowsAdding: presenter.allowsAdding,
                    onLeave: presenter.onLeaveDetails
                )
            }
    }
}

private struct PresentedLargeCard: View {
    let presenter: CardPresenter
    let presentation: CardPresenter.Presentation
    let actions: LargeCardActions
    let pages: (UUID) -> LargeCardPages

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The whole screen in global coordinates, including the parts behind the bars.
    @State private var screen = CGRect.zero

    var body: some View {
        let pages = pages(presentation.cardID)
        LargeCard(
            pages: pages,
            firstID: presentation.cardID,
            image: presentation.image,
            isHandingOver: presenter.isHandingOver,
            hasBackdrop: presenter.hasBackdrop,
            onOpenDetails: presenter.showsDetailsButton ? {
                presenter.openDetails(of: $0, reduceMotion: reduceMotion)
            } : nil,
            actions: actions,
            onReplace: { card, open in
                presenter.replace(card, reduceMotion: reduceMotion) {
                    open(card, presenter.flight)
                }
            },
            sourceFrame: { presenter.sourceFrame(of: $0, in: pages.pages, screen: screen) },
            onHideSource: { presenter.hiddenCardID = $0 },
            onClose: presenter.close
        )
        .onGeometryChange(for: CGRect.self) { geometry in
            let frame = geometry.frame(in: .global)
            let insets = geometry.safeAreaInsets
            return CGRect(
                x: frame.minX - insets.leading,
                y: frame.minY - insets.top,
                width: frame.width + insets.leading + insets.trailing,
                height: frame.height + insets.top + insets.bottom
            )
        } action: { frame in
            screen = frame
        }
    }
}

private struct CardSource: ViewModifier {
    let cardID: UUID

    @Environment(CardPresenter.self) private var presenter: CardPresenter?
    @State private var viewID = UUID()
    @State private var storage = FrameStorage()

    /// Keeps the frame without updating the view whenever the card scrolls.
    private final class FrameStorage {
        /// In global coordinates.
        var frame: CGRect?
    }

    func body(content: Content) -> some View {
        content
            .opacity(presenter?.isHidden(cardID) == true ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                storage.frame = newFrame
                register()
            }
            // Coming back to a screen doesn't change the frame, so that wouldn't report it again.
            .onAppear(perform: register)
            .onDisappear {
                presenter?.removeSource(withViewID: viewID, for: cardID)
            }
    }

    private func register() {
        guard let frame = storage.frame else { return }
        presenter?.addSource(CardPresenter.Source(viewID: viewID, frame: frame), for: cardID)
    }
}
