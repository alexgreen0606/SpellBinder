import SwiftData
import SwiftUI

/// The cards from a ManaBox export, each matched with its printing and sorted by where to put them.
struct ManaBoxImport {
    struct Card {
        let printing: ScryfallClient.CardResult
        let finish: CardFinish
        let language: CardLanguage
        let quantity: Int
    }

    struct Place: Identifiable {
        /// `nil` for cards that aren't in a binder, which go right into the import's destination.
        let binderName: String?
        var cards: [Card]

        var id: String? { binderName }
        var cardCount: Int { cards.reduce(0) { $0 + $1.quantity } }
    }

    /// In the order that they first appear in the file.
    private(set) var places: [Place] = []
    /// The entries that Scryfall has no printing for.
    private(set) var unknownEntries: [ManaBoxExport.Entry] = []

    var cardCount: Int { places.reduce(0) { $0 + $1.cardCount } }

    init(
        _ export: ManaBoxExport,
        printings: [ScryfallClient.CardIdentifier: ScryfallClient.CardResult]
    ) {
        var placeIndices: [String?: Int] = [:]
        for entry in export.entries {
            let printing = entry.identifiers.lazy.compactMap { printings[$0] }.first
            guard let printing else {
                unknownEntries.append(entry)
                continue
            }
            let card = Card(
                printing: printing,
                // Otherwise the card would never have a price.
                finish: printing.finishes.contains(entry.finish) ? entry.finish : printing.defaultFinish,
                language: entry.language ?? printing.language,
                quantity: entry.quantity
            )
            if let index = placeIndices[entry.binderName] {
                places[index].cards.append(card)
            } else {
                placeIndices[entry.binderName] = places.count
                places.append(Place(binderName: entry.binderName, cards: [card]))
            }
        }
    }

    /// The binder with this name directly inside `destination`, or at the top level if it's `nil`.
    static func binder(
        named name: String,
        in destination: CollectionNode?,
        context: ModelContext
    ) -> CollectionNode? {
        let children = try? context.fetch(
            FetchDescriptor(predicate: CollectionNode.isChild(of: destination))
        )
        return (children ?? []).inManualOrder().first { $0.kind == .binder && $0.name == name }
    }

    /// Adds every card to its binder in `destination`, or at the top level if it's `nil`. Makes the binders
    /// that aren't there yet, and raises the quantity of cards that already are.
    func add(to destination: CollectionNode?, in context: ModelContext) {
        let siblings = try? context.fetch(
            FetchDescriptor(predicate: CollectionNode.isChild(of: destination))
        )
        var sortedSiblings = (siblings ?? []).inManualOrder()
        for place in places {
            guard let name = place.binderName else {
                add(place.cards, to: destination, in: context)
                continue
            }
            if let binder = Self.binder(named: name, in: destination, context: context) {
                add(place.cards, to: binder, in: context)
            } else {
                let binder = CollectionNode(name: name, kind: .binder, color: .blue)
                sortedSiblings.place(binder, at: sortedSiblings.count)
                sortedSiblings.append(binder)
                context.insert(binder)
                binder.parent = destination
                add(place.cards, to: binder, in: context)
            }
        }
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
    }

    /// Does the same as `CollectionCard.add`, but without a fetch for each card, which would take too long for
    /// a whole collection.
    private func add(_ cards: [Card], to node: CollectionNode?, in context: ModelContext) {
        struct Key: Hashable {
            let printingID: UUID?
            let finish: CardFinish
            let language: CardLanguage
        }

        let existingCards = try? context.fetch(
            FetchDescriptor(predicate: CollectionCard.isInside(node))
        )
        var cardsByKey: [Key: CollectionCard] = [:]
        for card in existingCards ?? [] {
            cardsByKey[Key(printingID: card.printingID, finish: card.finish, language: card.language)] = card
        }
        for card in cards {
            let key = Key(printingID: card.printing.id, finish: card.finish, language: card.language)
            if let match = cardsByKey[key] {
                match.quantity += card.quantity
                continue
            }
            let newCard = CollectionCard(
                card: card.printing,
                finish: card.finish,
                language: card.language,
                quantity: card.quantity
            )
            context.insert(newCard)
            newCard.container = node
            cardsByKey[key] = newCard
        }
    }
}

extension ManaBoxExport.Entry {
    /// What to look up the printing by, best first. Scryfall sometimes replaces an ID.
    var identifiers: [ScryfallClient.CardIdentifier] {
        var identifiers: [ScryfallClient.CardIdentifier] = []
        if let scryfallID {
            identifiers.append(.id(scryfallID))
        }
        if !setCode.isEmpty, !collectorNumber.isEmpty {
            identifiers.append(.number(collectorNumber, setCode: setCode))
        }
        return identifiers
    }
}
