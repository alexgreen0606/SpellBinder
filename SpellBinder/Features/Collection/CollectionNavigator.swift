import SwiftUI

/// Decides which parts of the collection and the lists are on screen.
@Observable
final class CollectionNavigator {
    enum Sheet: Identifiable {
        /// Adds a card, starting with a place to add it to. Starts with the variants of a card if there is one.
        case card(destination: CardPlace, card: TappedCard? = nil)
        /// Adds a printing that's already chosen. Calls `onAdd` once it's added.
        case chosenCard(ScryfallClient.CardResult, onAdd: () -> Void)
        /// Changes every copy in a stack. Use `edit` to open this. `shownAs` is the ID of the stack that it
        /// was opened from, which can have fewer copies. The flight takes the card to its place in the form.
        case editCard(CollectionCardStack, shownAs: UUID, flight: CardFlight? = nil)
        /// Adds a node.
        case node(CollectionKind, place: CardPlace)
        case edit(CollectionNode)
        /// Adds everything in a file.
        case fileImport(destination: CardPlace)

        var id: String {
            switch self {
            case .card: "card"
            case .chosenCard: "chosenCard"
            case .editCard: "editCard"
            case .node(let kind, _): kind.rawValue
            case .edit: "edit"
            case .fileImport: "fileImport"
            }
        }
    }

    private var paths: [CardLibrary: [CollectionNode]] = [:]
    var sheet: Sheet?
    /// The node or card that the list with it should scroll to. `nil` again once it did.
    private(set) var revealedID: UUID?
    /// The library that it's in.
    private(set) var revealedLibrary = CardLibrary.collection
    /// Whether the list should stay where it is if the revealed card is already on screen.
    private(set) var revealsInPlace = false
    /// Brings a flight to the revealed card. `nil` until the list has scrolled there, and for nodes.
    @ObservationIgnored private var landing: ((CardFlight) -> Void)?

    /// The nodes that are open in a library, each inside the one before it.
    subscript(pathIn library: CardLibrary) -> [CollectionNode] {
        get { paths[library] ?? [] }
        set { paths[library] = newValue }
    }

    /// Opens the sheet for editing a card, along with every other copy of it in the same place. The flight takes the card to
    /// its place in the form.
    func edit(_ stack: CollectionCardStack, flight: CardFlight? = nil) {
        sheet = .editCard(stack.withAllCopiesInPlace, shownAs: stack.id, flight: flight)
    }

    /// Opens the node that a card is in and scrolls to the card. Doesn't animate, so do this while a sheet
    /// is in front.
    ///
    /// If it's `inPlace`, the list only scrolls if the card isn't on screen.
    func reveal(_ card: CollectionCard, inPlace: Bool = false) {
        reveal(card.uuid, at: card.place, inPlace: inPlace)
    }

    /// Does the same for a node, without opening the node itself.
    func reveal(_ node: CollectionNode) {
        reveal(node.uuid, at: node.place)
    }

    /// Opens a node. Doesn't animate, so do this while a sheet is in front.
    func open(_ node: CollectionNode) {
        withTransaction(\.disablesAnimations, true) {
            self[pathIn: node.library] = CardPlace(inside: node).path
        }
    }

    /// Waits until the list has scrolled to the revealed node or card. That can take a moment if the list wasn't on
    /// screen yet, like in another tab. Gives up after a while, in case the list never gets there.
    func waitUntilRevealed() async {
        let deadline = ContinuousClock.now + .seconds(1.5)
        while revealedID != nil, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Call this once the list has scrolled to the revealed node or card. `landing` brings a flight to the card, if it's on
    /// screen.
    func didReveal(landing: ((CardFlight) -> Void)? = nil) {
        self.landing = landing
        revealedID = nil
    }

    /// Closes a sheet with a form while its card flies to the place that was revealed. Only closes it if the card can't get
    /// there. `presenter` is the form's.
    func close(
        _ presenter: CardPresenter,
        flying item: LargeCardItem,
        image: Image?,
        close: @escaping () -> Void
    ) {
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

    private func reveal(_ id: UUID, at place: CardPlace, inPlace: Bool = false) {
        landing = nil
        revealsInPlace = inPlace
        let path = place.path
        if path != self[pathIn: place.library] {
            withTransaction(\.disablesAnimations, true) {
                self[pathIn: place.library] = path
            }
        }
        revealedLibrary = place.library
        revealedID = id
    }
}
