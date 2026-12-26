import SwiftUI

/// Decides which part of the collection is on screen.
@Observable
final class CollectionNavigator {
    enum Sheet: Identifiable {
        /// Adds a card, starting with a node to add it to, or `nil` for the top level.
        case card(destination: CollectionNode?)
        /// Adds a node to another one, or `nil` for the top level.
        case node(CollectionKind, parent: CollectionNode?)
        case edit(CollectionNode)
        /// Imports cards into a node, or into the top level if it's `nil`.
        case manaBoxImport(destination: CollectionNode?)

        var id: String {
            switch self {
            case .card: "card"
            case .node(let kind, _): kind.rawValue
            case .edit: "edit"
            case .manaBoxImport: "manaBoxImport"
            }
        }
    }

    /// The nodes that are open, each inside the one before it.
    var path: [CollectionNode] = []
    var sheet: Sheet?
    /// The card that the list with it should scroll to. The list then sets this back to `nil`.
    var revealedCardID: UUID?

    /// Opens the node that a card is in and scrolls to the card. Doesn't animate, so do this while a sheet
    /// is in front.
    func reveal(_ card: CollectionCard) {
        var newPath: [CollectionNode] = []
        var node = card.container
        while let current = node {
            newPath.insert(current, at: 0)
            node = current.parent
        }
        if newPath != path {
            withTransaction(\.disablesAnimations, true) {
                path = newPath
            }
        }
        revealedCardID = card.uuid
    }
}
