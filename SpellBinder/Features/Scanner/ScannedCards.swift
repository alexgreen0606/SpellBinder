import SwiftData
import SwiftUI

/// The cards that were scanned, and how to add them. Keeps them until the user is done checking them.
@Observable
final class ScannedCards {
    /// A card that was recognized, and how to add it.
    struct Entry: Identifiable {
        let id = UUID()
        var draft: CardDraft
        /// Whether the user has changed anything. More copies don't join it from then on.
        var isEdited = false
    }

    /// A card that wasn't recognized.
    struct UnknownCard: Identifiable {
        let id = UUID()
        /// The real card, upright.
        let picture: Image
    }

    /// Where to add the next cards. Each one can still go somewhere else.
    private(set) var destination: CardPlace
    /// The finish of the next cards. The ones that don't come in it get the closest one that they have. If it's `nil`, they
    /// get their default finish.
    var finish: CardFinish?
    private(set) var entries: [Entry] = []
    private(set) var unknownCards: [UnknownCard] = []
    /// The entry that the user is changing. It has to stay the same in the meantime.
    @ObservationIgnored var openEntryID: Entry.ID?

    init(destination: CardPlace, finish: CardFinish? = nil) {
        self.destination = destination
        self.finish = finish
    }

    /// Whether there are no cards, not even unknown ones.
    var isEmpty: Bool { entries.isEmpty && unknownCards.isEmpty }

    var cardCount: Int { entries.cardCount }

    /// The entries for each place that has any. The place for the next cards goes first, so that a card that's sent somewhere else
    /// moves below the rest.
    var sections: [(destination: CardPlace, entries: [Entry])] {
        let places = entries.map(\.draft.destination).reduce(into: [destination]) { places, place in
            if !places.contains(place) {
                places.append(place)
            }
        }
        return places
            .map { place in (place, entries.filter { $0.draft.destination == place }) }
            .filter { !$0.entries.isEmpty }
    }

    // MARK: - Changes

    func add(_ card: ScryfallClient.CardResult, count: Int = 1) {
        var draft = CardDraft(destination: destination)
        draft.card = card
        draft.quantity = count
        if let finish {
            draft.finish = card.closestFinish(to: finish)
        }
        let index = entries.firstIndex { entry in
            entry.draft.copyID == draft.copyID && entry.draft.destination == destination
                && !entry.isEdited && entry.id != openEntryID
        }
        if let index {
            entries[index].draft.quantity = min(CardForm.maxQuantity, entries[index].draft.quantity + count)
        } else {
            entries.append(Entry(draft: draft))
        }
    }

    func addUnknownCard(_ picture: Image) {
        unknownCards.append(UnknownCard(picture: picture))
    }

    func update(_ id: Entry.ID, with draft: CardDraft) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].draft = draft
        entries[index].isEdited = true
    }

    /// Moves everything that would go to a place. The next cards follow if that's where they would go too.
    func moveAll(from oldDestination: CardPlace, to newDestination: CardPlace) {
        for index in entries.indices where entries[index].draft.destination == oldDestination {
            entries[index].draft.destination = newDestination
        }
        if destination == oldDestination {
            destination = newDestination
        }
    }

    /// Replaces an unknown card with the one that the user chose for it.
    func identify(_ id: UnknownCard.ID, as draft: CardDraft) {
        unknownCards.removeAll { $0.id == id }
        entries.append(Entry(draft: draft, isEdited: true))
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        unknownCards.removeAll { $0.id == id }
    }

    // MARK: - Saving

    /// Adds every recognized card to its destination. They all stay here too, so this should only happen once.
    func save(in context: ModelContext, prices: CardPrices) {
        // Has to be the same for every card, so that they're sorted by name when they're sorted by date.
        let date = Date.now
        for draft in entries.map(\.draft) {
            guard let card = draft.card else { continue }
            CollectionCard.add(
                card,
                finish: draft.finish,
                language: draft.language,
                quantity: draft.quantity,
                dateAdded: date,
                to: draft.destination,
                in: context
            )
        }
        for library in CardLibrary.allCases {
            CollectionCard.shareFavorites(in: library, context: context)
        }
        prices.update(from: entries.compactMap(\.draft.card))
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
    }
}

extension [ScannedCards.Entry] {
    /// Includes every copy.
    var cardCount: Int { reduce(0) { $0 + $1.draft.quantity } }
}

private extension ScryfallClient.CardResult {
    /// A finish that the printing comes in. Any kind of foil is closer to another than to none.
    func closestFinish(to finish: CardFinish) -> CardFinish {
        if finishes.contains(finish) { return finish }
        let foil = finish == .regular ? nil : finishes.first { $0 != .regular }
        return foil ?? defaultFinish
    }
}
