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

    /// A view that shows a card in the list.
    fileprivate struct Source {
        let viewID: UUID
        /// In global coordinates.
        let frame: CGRect
        let isWholeCard: Bool
    }

    fileprivate(set) var presentation: Presentation?
    /// The card in the list that's hidden, so it looks like the large one is the same card.
    fileprivate var hiddenCardID: String?
    /// Where the cards in the list are, by card ID. Not observed, because they're only needed when zooming.
    @ObservationIgnored fileprivate var sources: [String: Source] = [:]
    /// Where the list is, without what's behind the bars.
    @ObservationIgnored fileprivate var listFrame = CGRect.zero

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

    /// Where a card can zoom from or to. `nil` if it's not on screen.
    fileprivate func source(of cardID: String) -> CardCarouselSource? {
        guard let source = sources[cardID], source.frame.intersects(listFrame) else { return nil }
        return CardCarouselSource(frame: source.frame, isSameCard: source.isWholeCard)
    }
}

private extension CollectionCard {
    var presentationID: String { uuid.uuidString }
}

extension View {
    /// Lets `presenter` show any of `cards` large. Their views have to use `collectionCardSource`.
    func collectionCardDetail(
        _ presenter: CollectionCardPresenter,
        cards: [CollectionCard]
    ) -> some View {
        modifier(CollectionCardDetail(presenter: presenter, cards: cards))
    }

    /// Marks the view that a card zooms out of and back into. Set `isWholeCard` to `false` if it only shows
    /// a part, like the artwork.
    func collectionCardSource(_ card: CollectionCard, isWholeCard: Bool) -> some View {
        modifier(CollectionCardSource(card: card, isWholeCard: isWholeCard))
    }
}

private struct CollectionCardDetail: ViewModifier {
    @Bindable var presenter: CollectionCardPresenter
    let cards: [CollectionCard]

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                presenter.listFrame = frame
            }
            // Unlike an overlay, a clear cover also sits above the tab bar.
            .fullScreenCover(item: $presenter.presentation) { presentation in
                CollectionCardCarousel(presenter: presenter, presentation: presentation, cards: cards)
                    .presentationBackground(.clear)
            }
    }
}

private struct CollectionCardCarousel: View {
    let presenter: CollectionCardPresenter
    let presentation: CollectionCardPresenter.Presentation
    let cards: [CollectionCard]

    @State private var currentID: String?

    init(
        presenter: CollectionCardPresenter,
        presentation: CollectionCardPresenter.Presentation,
        cards: [CollectionCard]
    ) {
        self.presenter = presenter
        self.presentation = presentation
        self.cards = cards
        _currentID = State(initialValue: presentation.cardID)
    }

    var body: some View {
        CardCarousel(
            items: cards.map { card in
                CardCarouselItem(
                    id: card.presentationID,
                    name: card.printedName,
                    url: card.imageURL,
                    largeURL: card.largeImageURL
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
    let isWholeCard: Bool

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
                    frame: frame,
                    isWholeCard: isWholeCard
                )
            }
            .onDisappear {
                // The card may already have a new view, like after switching between rows and a grid.
                if presenter.sources[card.presentationID]?.viewID == id {
                    presenter.sources[card.presentationID] = nil
                }
            }
    }
}
