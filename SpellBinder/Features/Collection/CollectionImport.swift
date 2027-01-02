import SwiftData
import SwiftUI

/// Everything in a file from SpellBinder or another app, with each card matched with its printing. Goes into a new node
/// that's named after the file.
struct CollectionImport {
    struct Card {
        let printing: ScryfallClient.CardResult
        let finish: CardFinish
        let language: CardLanguage
        let quantity: Int
        let dateAdded: Date?
        let isFavorite: Bool
    }

    struct Node {
        let name: String
        let kindName: String
        let colorName: String
        let cardSortingName: String?
        let cardGroupingName: String?
        let children: [Node]
        let cards: [Card]

        var color: NodeColor { NodeColor(rawValue: colorName) ?? .label }

        /// Includes the ones in nodes inside this one.
        var cardCount: Int {
            cards.reduce(0) { $0 + $1.quantity } + children.reduce(0) { $0 + $1.cardCount }
        }
    }

    /// What everything goes into.
    let root: Node
    /// The cards that Scryfall has no printing for.
    let unknownCards: [CollectionArchive.Card]

    var isEmpty: Bool { root.children.isEmpty && root.cards.isEmpty }

    /// Makes everything fit in `library`, even if it's from the other one. Leaves out nodes with nothing to import in them
    /// unless it `keepsEmptyNodes`.
    init(
        _ archive: CollectionArchive,
        named name: String,
        for library: CardLibrary,
        keepsEmptyNodes: Bool,
        printings: [ScryfallClient.CardIdentifier: ScryfallClient.CardResult]
    ) {
        var unknownCards: [CollectionArchive.Card] = []
        let isSameLibrary = archive.libraryName == library.rawValue

        func makeCard(_ card: CollectionArchive.Card) -> Card? {
            guard let printing = card.identifiers.lazy.compactMap({ printings[$0] }).first else {
                unknownCards.append(card)
                return nil
            }
            let finish = CardFinish(rawValue: card.finishName) ?? .regular
            return Card(
                printing: printing,
                // Otherwise the card would never have a price.
                finish: printing.finishes.contains(finish) ? finish : printing.defaultFinish,
                language: card.languageCode.map(CardLanguage.init) ?? printing.language,
                quantity: card.quantity,
                dateAdded: card.dateAdded,
                // A favorite in the collection isn't a grail in the lists, or the other way around.
                isFavorite: card.isFavorite && isSameLibrary
            )
        }

        func makeNode(_ node: CollectionArchive.Node, named name: String, kindName: String) -> Node {
            Node(
                name: name,
                kindName: kindName,
                colorName: node.colorName,
                cardSortingName: node.cardSortingName,
                cardGroupingName: node.cardGroupingName,
                children: node.children.compactMap { child in
                    // Keeps kinds that only a newer version of the app knows.
                    let kindName = isSameLibrary ? child.kindName : library.importedKind.rawValue
                    let node = makeNode(child, named: child.name, kindName: kindName)
                    return keepsEmptyNodes || node.cardCount > 0 ? node : nil
                },
                cards: node.cards.compactMap(makeCard)
            )
        }

        root = makeNode(archive.root, named: name, kindName: library.importKind.rawValue)
        self.unknownCards = unknownCards
    }

    /// Adds everything to a new node at `destination`, below the existing ones. Returns that node.
    func add(to destination: CardPlace, in context: ModelContext) -> CollectionNode {
        let siblings = try? context.fetch(
            FetchDescriptor(predicate: CollectionNode.isDirectly(at: destination))
        )
        let node = add(root, to: destination, below: (siblings ?? []).inManualOrder(), in: context)
        CollectionCard.shareFavorites(in: destination.library, context: context)
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
        return node
    }

    private func add(
        _ node: Node,
        to place: CardPlace,
        below sortedSiblings: [CollectionNode],
        in context: ModelContext
    ) -> CollectionNode {
        let newNode = CollectionNode(name: node.name, kind: place.library.importedKind, color: node.color)
        newNode.kindName = node.kindName
        newNode.colorName = node.colorName
        newNode.cardSortingName = node.cardSortingName
        newNode.cardGroupingName = node.cardGroupingName
        sortedSiblings.place(newNode, at: sortedSiblings.count)
        context.insert(newNode)
        newNode.place = place

        let newPlace = CardPlace(inside: newNode)
        var newChildren: [CollectionNode] = []
        for child in node.children {
            newChildren.append(add(child, to: newPlace, below: newChildren, in: context))
        }
        add(node.cards, to: newPlace, in: context)
        return newNode
    }

    /// Joins copies of the same card that were added at the same time.
    private func add(_ cards: [Card], to place: CardPlace, in context: ModelContext) {
        struct ID: Hashable {
            let copyID: CollectionCard.CopyID
            let dateAdded: Date?
        }

        var cardsByID: [ID: CollectionCard] = [:]
        for card in cards {
            let id = ID(
                copyID: CollectionCard.CopyID(
                    printingID: card.printing.id,
                    finish: card.finish,
                    language: card.language
                ),
                dateAdded: card.dateAdded
            )
            if let match = cardsByID[id] {
                match.quantity += card.quantity
                match.isFavorite = match.isFavorite || card.isFavorite
                continue
            }
            let newCard = CollectionCard.add(
                card.printing,
                finish: card.finish,
                language: card.language,
                quantity: card.quantity,
                to: place,
                in: context
            )
            newCard.dateAdded = card.dateAdded
            newCard.isFavorite = card.isFavorite
            cardsByID[id] = newCard
        }
    }
}
