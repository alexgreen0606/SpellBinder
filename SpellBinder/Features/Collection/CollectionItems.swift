import Foundation

/// Nodes and copies of cards that something happens to together, like being deleted or transferred.
struct CollectionItems: Identifiable {
    struct Copies {
        let card: CollectionCard
        /// Can be fewer than there are of the card.
        let quantity: Int
    }

    let id = UUID()
    var nodes: [CollectionNode] = []
    var copies: [Copies] = []

    /// How many copies there are of all the cards together.
    var cardCount: Int { copies.reduce(0) { $0 + $1.quantity } }

    var count: Int { nodes.count + cardCount }

    /// Where all of these are, or `nil` if they're in different places.
    var place: CardPlace? {
        let places = Set(nodes.map(\.place) + copies.map(\.card.place))
        return places.count == 1 ? places.first : nil
    }

    /// What to call all of these together, like "boxes" or "card", or "items" if there are different kinds.
    var noun: String {
        if nodes.isEmpty {
            return cardCount == 1 ? String(localized: "card") : String(localized: "cards")
        }
        let kinds = Set(nodes.map(\.kind))
        let kind = kinds.count == 1 && copies.isEmpty ? nodes[0].kind : nil
        let isOne = count == 1
        return switch kind {
        case .group: isOne ? String(localized: "group") : String(localized: "groups")
        case .shelf: isOne ? String(localized: "shelf") : String(localized: "shelves")
        case .binder: isOne ? String(localized: "binder") : String(localized: "binders")
        case .box: isOne ? String(localized: "box") : String(localized: "boxes")
        case .list: isOne ? String(localized: "list") : String(localized: "lists")
        // Different kinds, or one that only a newer version of the app knows.
        case nil: isOne ? String(localized: "item") : String(localized: "items")
        }
    }
}
