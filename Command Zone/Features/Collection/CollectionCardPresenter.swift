import SwiftUI

/// Shows a card in the collection large, over the whole screen, with the cards around it to swipe to.
@Observable
final class CollectionCardPresenter {
    struct Presentation: Identifiable {
        let id = UUID()
        /// The card to start with.
        let cardID: String
        /// That card's image, if it has loaded.
        let image: Image?
    }

    /// A view that shows a card in its case in the list.
    fileprivate struct Source {
        let viewID: UUID
        /// In global coordinates.
        let frame: CGRect
    }

    fileprivate(set) var presentation: Presentation?
    /// The card in the list that's hidden, so it looks like the large one is the same card.
    fileprivate var hiddenCardID: String?
    /// Where the cards in the list are, by card ID. Not observed, because they're only needed when zooming.
    @ObservationIgnored fileprivate var sources: [String: Source] = [:]

    func open(_ card: CollectionCard, image: Image?) {
        // The large card animates itself.
        withTransaction(\.disablesAnimations, true) {
            presentation = Presentation(cardID: card.presentationID, image: image)
        }
    }

    fileprivate func close() {
        withTransaction(\.disablesAnimations, true) {
            presentation = nil
        }
    }

    /// Where a card can zoom from or to, even if that's off screen. `nil` if the list hasn't loaded its view.
    fileprivate func source(of cardID: String) -> CardCarouselSource? {
        sources[cardID].map { CardCarouselSource(frame: $0.frame, isSameCard: true) }
    }
}

private extension CollectionCard {
    var presentationID: String { uuid.uuidString }
}

extension View {
    /// Lets `presenter` show the card of any of `stacks` large. Their views have to use `collectionCardSource`.
    func collectionCardDetail(
        _ presenter: CollectionCardPresenter,
        stacks: [CollectionCardStack]
    ) -> some View {
        modifier(CollectionCardDetail(presenter: presenter, stacks: stacks))
    }

    /// Marks the `GradedCard` that a card zooms out of and back into.
    func collectionCardSource(_ card: CollectionCard) -> some View {
        modifier(CollectionCardSource(card: card))
    }
}

private struct CollectionCardDetail: ViewModifier {
    @Bindable var presenter: CollectionCardPresenter
    let stacks: [CollectionCardStack]

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            // Unlike an overlay, a clear cover also sits above the tab bar.
            .fullScreenCover(item: $presenter.presentation) { presentation in
                CollectionCardCarousel(presenter: presenter, presentation: presentation, stacks: stacks)
                    .presentationBackground(.clear)
            }
    }
}

private struct CollectionCardCarousel: View {
    let presenter: CollectionCardPresenter
    let presentation: CollectionCardPresenter.Presentation
    let stacks: [CollectionCardStack]

    @Environment(CardPrices.self) private var prices
    @State private var currentID: String?

    init(
        presenter: CollectionCardPresenter,
        presentation: CollectionCardPresenter.Presentation,
        stacks: [CollectionCardStack]
    ) {
        self.presenter = presenter
        self.presentation = presentation
        self.stacks = stacks
        _currentID = State(initialValue: presentation.cardID)
    }

    var body: some View {
        CardCarousel(
            items: stacks.map { stack in
                let card = stack.card
                return CardCarouselItem(
                    id: card.presentationID,
                    name: card.printedName,
                    url: card.imageURL,
                    largeURL: card.largeImageURL,
                    details: stack.details(with: prices)
                )
            },
            currentID: $currentID,
            image: presentation.image,
            source: presenter.source,
            onHideSource: { presenter.hiddenCardID = $0 },
            onClose: presenter.close
        )
    }
}

private struct CollectionCardSource: ViewModifier {
    let card: CollectionCard

    @Environment(CollectionCardPresenter.self) private var presenter
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .opacity(presenter.hiddenCardID == card.presentationID ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                presenter.sources[card.presentationID] = CollectionCardPresenter.Source(
                    viewID: id,
                    frame: frame
                )
            }
            .onDisappear {
                // The card may already have a new view, like if it moved to another row.
                if presenter.sources[card.presentationID]?.viewID == id {
                    presenter.sources[card.presentationID] = nil
                }
            }
    }
}
