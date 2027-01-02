import SwiftData
import SwiftUI

/// Decides which parts of the collection and the lists are on screen.
@Observable
final class CollectionNavigator {
    enum Sheet: Identifiable {
        /// Adds a card, starting with a place to add it to. Starts with the variants of a card if there is one. The flight takes
        /// that to its place among them.
        case card(destination: CardPlace, card: TappedCard? = nil, flight: CardFlight? = nil)
        /// Adds a printing that's already chosen. Calls `onAdd` once it's added.
        case chosenCard(ScryfallClient.CardResult, onAdd: () -> Void)
        /// Changes every copy in a stack. Use `edit` to open this. `shownAs` is the ID of the stack that it
        /// was opened from, which can have fewer copies. The flight takes the card to its place in the form.
        case editCard(CollectionCardStack, shownAs: UUID, flight: CardFlight? = nil)
        /// Adds a node.
        case node(CollectionKind, place: CardPlace)
        case edit(CollectionNode)
        /// Adds every card in photos and videos, or everything in a file.
        case cardImport(destination: CardPlace)

        var id: String {
            switch self {
            case .card: "card"
            case .chosenCard: "chosenCard"
            case .editCard: "editCard"
            case .node(let kind, _): kind.rawValue
            case .edit: "edit"
            case .cardImport: "cardImport"
            }
        }
    }

    /// The camera, for adding cards by scanning them.
    struct Scan: Identifiable {
        let id = UUID()
        /// The place to start with for adding the cards.
        let destination: CardPlace
    }

    /// The user's way to the place in a notice.
    struct Visit: Equatable {
        let id = UUID()
        let library: CardLibrary
    }

    private var paths: [CardLibrary: [CollectionNode]] = [:]
    var sheet: Sheet?
    var scan: Scan?
    /// The library whose tab is open, if any.
    var openLibrary: CardLibrary?
    /// Says where the latest cards went, until it goes away by itself.
    var notice: Notice?
    /// Whether the camera has cards that aren't added yet. Leaving it would lose them.
    var hasScannedCards = false
    /// The latest one. Everything in front of the lists closes for it.
    private(set) var visit: Visit?
    /// The card that the list with it should find. `nil` again once it did.
    private(set) var revealedID: UUID?
    /// Where it's kept.
    private(set) var revealedPlace = CardPlace(topLevelOf: .collection)
    /// Whether the list should scroll to the revealed card, instead of only looking for it on screen.
    private(set) var scrollsToRevealed = true
    /// Brings a flight to the revealed card. `nil` until the list has found it, or if it isn't on screen.
    @ObservationIgnored private var landing: ((CardFlight) -> Void)?

    /// The nodes that are open in a library, each somewhere inside the one before it. Search results can skip the ones in between.
    subscript(pathIn library: CardLibrary) -> [CollectionNode] {
        get { paths[library] ?? [] }
        set { paths[library] = newValue }
    }

    /// Whether the last open page of a library is the one for `place`.
    func isOpen(_ place: CardPlace) -> Bool {
        self[pathIn: place.library].last == place.node
    }

    // MARK: - Notices

    /// Tells the user where cards went. Call this when the sheet for that closes.
    func notify(_ action: Notice.Action, cardCount: Int, to places: [CardPlace]) {
        let items = cardCount == 1 ? String(localized: "1 card") : String(localized: "\(cardCount) cards")
        notify(action, items, to: places)
    }

    /// `items` says how many there are and what they're called.
    func notify(_ action: Notice.Action, _ items: String, to places: [CardPlace]) {
        notice = Notice(action, items, to: places)
    }

    /// Whether a notice should have a button. Not if its place is already open, or if leaving would lose something.
    func canOpen(_ target: Notice.Target) -> Bool {
        let isOpen = scan == nil && openLibrary == target.library && self[pathIn: target.library].last == target.path.last
        return !isOpen && !hasScannedCards
    }

    /// Closes everything in front of the lists and goes to a notice's place.
    func open(_ target: Notice.Target) {
        notice = nil
        // Something in it could have been deleted in the meantime.
        guard target.path.allSatisfy({ $0.modelContext != nil && !$0.isDeleted }) else { return }
        withTransaction(\.disablesAnimations, scan != nil || openLibrary != target.library) {
            self[pathIn: target.library] = target.path
        }
        visit = Visit(library: target.library)
        sheet = nil
        scan = nil
    }

    // MARK: - Cards

    /// Opens the sheet for editing a card, along with every other copy of it in the same place. The flight takes the card to
    /// its place in the form.
    func edit(_ stack: CollectionCardStack, flight: CardFlight? = nil) {
        sheet = .editCard(stack.withAllCopiesInPlace, shownAs: stack.id, flight: flight)
    }

    /// Opens the node that a card is in and scrolls to the card. Doesn't animate, so do this while a sheet is in front.
    ///
    /// Only for when the user asks to see the card. Sheets always go back to what opened them once they're done.
    func reveal(_ card: CollectionCard) {
        let place = card.place
        if !isOpen(place) {
            withTransaction(\.disablesAnimations, true) {
                self[pathIn: place.library] = place.path
            }
        }
        find(card, scrolls: true)
    }

    private func find(_ card: CollectionCard, scrolls: Bool) {
        landing = nil
        scrollsToRevealed = scrolls
        revealedPlace = card.place
        revealedID = card.uuid
    }

    /// Call this once the list has found the revealed card. `landing` brings a flight to it, if it's on screen.
    func didReveal(landing: ((CardFlight) -> Void)? = nil) {
        self.landing = landing
        revealedID = nil
    }

    /// Closes a sheet with a form that was opened from a list. The form's card flies to where `card` is in the list, if that's on
    /// screen. The list stays where it is either way. `presenter` is the form's.
    func close(
        _ presenter: CardPresenter,
        flying item: LargeCardItem,
        image: Image?,
        to card: CollectionCard,
        close: @escaping () -> Void
    ) async {
        let place = card.place
        // The open page can also have cards from further inside among its search results.
        let openNode = self[pathIn: place.library].last
        guard openLibrary == place.library, openNode == nil || place.path.contains(where: { $0 == openNode }) else {
            close()
            return
        }
        find(card, scrolls: false)
        // Gives up after a while, in case the list never gets the card.
        let deadline = ContinuousClock.now + .seconds(1)
        while revealedID != nil, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
        revealedID = nil
        guard let landing else {
            close()
            return
        }
        self.landing = nil
        presenter.fly(item, image: image, label: item.details) { _, flight in
            landing(flight)
            close()
        }
    }
}
