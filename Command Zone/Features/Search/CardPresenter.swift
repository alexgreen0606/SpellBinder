import SwiftUI

/// Shows a card large, over the whole screen, with the cards around it to swipe to. Its details can take the place
/// of that.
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
    fileprivate var details: CardDetailsRequest?
    /// The details to open as soon as the large card is gone.
    ///
    /// They can't open over it instead. SwiftUI sometimes makes a full-screen cover again when a sheet opens over
    /// it, which closes the sheet.
    @ObservationIgnored private var nextDetails: CardDetailsRequest?
    /// Takes the large card to its place in the details.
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

    fileprivate func close() {
        withTransaction(\.disablesAnimations, true) {
            presentation = nil
        }
    }

    /// Replaces the large card with its details.
    fileprivate func openDetails(_ request: CardDetailsRequest) {
        guard nextDetails == nil else { return }
        nextDetails = request
        hiddenCardID = nil
        close()
    }

    fileprivate func didClose(reduceMotion: Bool) {
        if !reduceMotion, let nextDetails {
            // Any earlier, and there would be two backdrops for a moment.
            flight.start(nextDetails)
        }
        details = nextDetails
        nextDetails = nil
    }
}

extension View {
    /// Lets `presenter` show any of `items` large. Their views have to use `cardSource`.
    ///
    /// Calls `onShow` with every card that the user swipes to, starting with the one that opened. `footer`
    /// goes after the last card.
    func cardCarousel(
        _ presenter: CardPresenter,
        items: @escaping () -> [CardCarouselItem],
        onShow: @escaping (UUID) -> Void = { _ in },
        @ViewBuilder footer: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        modifier(CardCarouselPresentation(presenter: presenter, items: items, onShow: onShow, footer: footer))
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
    @ViewBuilder let footer: () -> Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            // Unlike an overlay, a clear cover also sits above the tab bar.
            .fullScreenCover(item: $presenter.presentation) {
                presenter.didClose(reduceMotion: reduceMotion)
            } content: { presentation in
                PresentedCardCarousel(
                    presenter: presenter,
                    presentation: presentation,
                    items: items,
                    onShow: onShow,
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
    @ViewBuilder let footer: () -> Footer

    @State private var currentID: UUID?

    init(
        presenter: CardPresenter,
        presentation: CardPresenter.Presentation,
        items: @escaping () -> [CardCarouselItem],
        onShow: @escaping (UUID) -> Void,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.presenter = presenter
        self.presentation = presentation
        self.items = items
        self.onShow = onShow
        self.footer = footer
        _currentID = State(initialValue: presentation.cardID)
    }

    var body: some View {
        CardCarousel(
            items: items(),
            currentID: $currentID,
            image: presentation.image,
            onOpenDetails: presenter.showsDetailsButton ? { presenter.openDetails($0) } : nil,
            // Can be off screen. There's none if the view of the card hasn't loaded.
            sourceFrame: { presenter.sources[$0]?.frame },
            onHideSource: { presenter.hiddenCardID = $0 },
            onClose: presenter.close,
            footer: footer
        )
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

    func body(content: Content) -> some View {
        content
            .opacity(presenter?.hiddenCardID == cardID ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                presenter?.sources[cardID] = CardPresenter.Source(viewID: viewID, frame: frame)
            }
            .onDisappear {
                // The card may already have a new view, like if it moved to another row.
                if presenter?.sources[cardID]?.viewID == viewID {
                    presenter?.sources[cardID] = nil
                }
            }
    }
}
