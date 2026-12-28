import SwiftUI

/// Shows a card large, over the whole screen, with the cards around it to swipe to. Its details, or a sheet to add
/// it to the collection, can take the place of that.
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

    /// Whether the large card has a button for its details.
    let showsDetailsButton: Bool
    fileprivate(set) var presentation: Presentation?
    fileprivate var details: ExpandedCard?
    /// Opens the sheet that takes the large card's place, as soon as that's gone.
    ///
    /// The sheet can't open over it instead. SwiftUI sometimes makes a full-screen cover again when a sheet opens
    /// over it, which closes the sheet.
    @ObservationIgnored private var openReplacement: (() -> Void)?
    /// Whether everything around the large card fades out, because `flight` is taking over.
    fileprivate private(set) var isHandingOver = false
    /// Takes the large card to its place in that sheet.
    fileprivate let flight = CardFlight()
    /// The card that's hidden, so it looks like the large one is the same card.
    fileprivate var hiddenCardID: UUID?
    /// Where the cards are, by card ID. Not observed, because they're only needed when zooming.
    @ObservationIgnored fileprivate var sources: [UUID: Source] = [:]

    init(showsDetailsButton: Bool = true) {
        self.showsDetailsButton = showsDetailsButton
    }

    func open(_ cardID: UUID, image: Image?) {
        // The large card animates itself.
        withTransaction(\.disablesAnimations, true) {
            presentation = Presentation(cardID: cardID, image: image)
        }
    }

    /// Where a card's case is on the presenting screen, in global coordinates. `nil` if it's unknown.
    ///
    /// Grids only have views for the cards near the screen. Any other one is in the same column as some of those, but
    /// past the edge of `screen`.
    fileprivate func sourceFrame(of cardID: UUID, in items: [CardCarouselItem], screen: CGRect) -> CGRect? {
        if let source = sources[cardID] {
            return source.frame
        }
        guard let index = items.firstIndex(where: { $0.id == cardID }), let column = items[index].column else {
            return nil
        }
        let visibleCards = items.enumerated().compactMap { index, item in
            sources[item.id].map { (index: index, column: item.column, frame: $0.frame) }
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
        var frame = neighbor.frame
        frame.origin.y = index < neighbor.index ? screen.minY - frame.height - margin : screen.maxY + margin
        return frame
    }

    fileprivate func close() {
        withTransaction(\.disablesAnimations, true) {
            presentation = nil
        }
    }

    /// Replaces the large card with its details.
    fileprivate func openDetails(of card: ExpandedCard, reduceMotion: Bool) {
        replace(card, reduceMotion: reduceMotion) { [weak self] in
            self?.details = card
        }
    }

    /// Replaces the large card with the sheet that `open` opens. The sheet has to tell `flight` where to land.
    fileprivate func replace(_ card: ExpandedCard, reduceMotion: Bool, open: @escaping () -> Void) {
        guard openReplacement == nil else { return }
        openReplacement = open
        guard !reduceMotion else {
            hiddenCardID = nil
            close()
            return
        }

        flight.start(card)
        withAnimation(.linear(duration: CardFlight.handoverDuration)) {
            isHandingOver = true
        }
        Task {
            try? await Task.sleep(for: .seconds(CardFlight.handoverDuration + 0.02))
            close()
            await showHiddenCardBehindSheet()
        }
    }

    /// Puts the hidden card back once the sheet covers it. Any earlier, and it would appear in its place while the large
    /// one is still on its way to the sheet.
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
        openReplacement?()
        openReplacement = nil
    }
}

extension View {
    /// Lets `presenter` show any of `items` large. Their views have to use `cardSource`.
    ///
    /// Calls `onShow` with every card that the user swipes to, starting with the one that opened. `footer`
    /// goes after the last card.
    ///
    /// The large card has a button for each of the `actions`.
    func cardCarousel(
        _ presenter: CardPresenter,
        actions: CardCarouselActions = CardCarouselActions(),
        items: @escaping () -> [CardCarouselItem],
        onShow: @escaping (UUID) -> Void = { _ in },
        @ViewBuilder footer: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        modifier(
            CardCarouselPresentation(
                presenter: presenter,
                items: items,
                onShow: onShow,
                actions: actions,
                footer: footer
            )
        )
    }

    /// Marks the `GradedCard` that a card zooms out of and back into. Does nothing outside of `cardCarousel`.
    func cardSource(_ cardID: UUID) -> some View {
        modifier(CardSource(cardID: cardID))
    }
}

private struct CardCarouselPresentation<Footer: View>: ViewModifier {
    @Bindable var presenter: CardPresenter
    let items: () -> [CardCarouselItem]
    let onShow: (UUID) -> Void
    let actions: CardCarouselActions
    @ViewBuilder let footer: () -> Footer

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            // Unlike an overlay, a clear cover also sits above the tab bar.
            .fullScreenCover(item: $presenter.presentation, onDismiss: presenter.didClose) { presentation in
                PresentedCardCarousel(
                    presenter: presenter,
                    presentation: presentation,
                    items: items,
                    onShow: onShow,
                    actions: actions,
                    footer: footer
                )
                .presentationBackground(.clear)
            }
            .sheet(item: $presenter.details, onDismiss: presenter.flight.end) { details in
                CardDetailsView(item: details.item, image: details.image, flight: presenter.flight)
            }
    }
}

private struct PresentedCardCarousel<Footer: View>: View {
    let presenter: CardPresenter
    let presentation: CardPresenter.Presentation
    let items: () -> [CardCarouselItem]
    let onShow: (UUID) -> Void
    let actions: CardCarouselActions
    @ViewBuilder let footer: () -> Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentID: UUID?
    /// The whole screen in global coordinates, including the parts behind the bars.
    @State private var screen = CGRect.zero

    init(
        presenter: CardPresenter,
        presentation: CardPresenter.Presentation,
        items: @escaping () -> [CardCarouselItem],
        onShow: @escaping (UUID) -> Void,
        actions: CardCarouselActions,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.presenter = presenter
        self.presentation = presentation
        self.items = items
        self.onShow = onShow
        self.actions = actions
        self.footer = footer
        _currentID = State(initialValue: presentation.cardID)
    }

    var body: some View {
        let items = items()
        CardCarousel(
            items: items,
            currentID: $currentID,
            image: presentation.image,
            isHandingOver: presenter.isHandingOver,
            onOpenDetails: presenter.showsDetailsButton ? {
                presenter.openDetails(of: $0, reduceMotion: reduceMotion)
            } : nil,
            actions: actions,
            onReplace: { card, open in
                presenter.replace(card, reduceMotion: reduceMotion) {
                    open(card, presenter.flight)
                }
            },
            // Can be off screen.
            sourceFrame: { presenter.sourceFrame(of: $0, in: items, screen: screen) },
            onHideSource: { presenter.hiddenCardID = $0 },
            onClose: presenter.close,
            footer: footer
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
        .onChange(of: currentID, initial: true) {
            if let currentID {
                onShow(currentID)
            }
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
            .opacity(presenter?.hiddenCardID == cardID ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                storage.frame = newFrame
                register()
            }
            // Coming back to a screen doesn't change the frame, so that wouldn't report it again.
            .onAppear(perform: register)
            .onDisappear {
                // The card may already have a new view, like if it moved to another row.
                if presenter?.sources[cardID]?.viewID == viewID {
                    presenter?.sources[cardID] = nil
                }
            }
    }

    private func register() {
        guard let frame = storage.frame else { return }
        presenter?.sources[cardID] = CardPresenter.Source(viewID: viewID, frame: frame)
    }
}
