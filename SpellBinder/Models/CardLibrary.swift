import SwiftUI

/// One of the separate trees of nodes and cards. Each has a tab of its own.
///
/// The raw values are stored, so they can't change.
nonisolated enum CardLibrary: String, CaseIterable, Sendable {
    /// The cards that the user owns.
    case collection
    /// Any other cards that the user keeps track of, like ones to buy.
    case lists

    var name: LocalizedStringResource {
        switch self {
        case .collection: "Collection"
        case .lists: "Lists"
        }
    }

    var systemImage: String {
        switch self {
        case .collection: "books.vertical"
        case .lists: "rectangle.grid.3x2"
        }
    }

    /// The kinds of nodes that it can have.
    var kinds: [CollectionKind] {
        switch self {
        case .collection: [.group, .shelf, .binder, .box]
        case .lists: [.list]
        }
    }

    /// The kind of node that's made for each import, to put everything into.
    var importKind: CollectionKind {
        switch self {
        case .collection: .group
        case .lists: .list
        }
    }

    /// The kind that nodes from another app or library turn into.
    var importedKind: CollectionKind {
        switch self {
        case .collection: .binder
        case .lists: .list
        }
    }
}

/// What a library calls its favorites. The ones in the lists are the user's grails.
extension CardLibrary {
    var favoritesName: LocalizedStringResource {
        switch self {
        case .collection: "Favorites"
        case .lists: "Grails"
        }
    }

    /// Goes next to `favoritesName`.
    var favoritesImage: Image {
        switch self {
        case .collection: Image(systemName: "star")
        case .lists: Image(.chalice)
        }
    }

    /// The title of a button that makes a card a favorite, or no longer one.
    func favoriteTitle(isFavorite: Bool) -> String {
        switch self {
        case .collection: isFavorite ? String(localized: "Unfavorite") : String(localized: "Favorite")
        case .lists: isFavorite ? String(localized: "Remove from Grails") : String(localized: "Add to Grails")
        }
    }

    /// Filled if the card is a favorite.
    func favoriteImage(isFavorite: Bool) -> Image {
        switch self {
        case .collection: Image(systemName: isFavorite ? "star.fill" : "star")
        case .lists: Image(isFavorite ? .chaliceFill : .chalice)
        }
    }

    /// The same for menus from UIKit.
    func favoriteMenuImage(isFavorite: Bool) -> UIImage? {
        switch self {
        case .collection: UIImage(systemName: isFavorite ? "star.fill" : "star")
        case .lists: UIImage(resource: isFavorite ? .chaliceFill : .chalice)
        }
    }
}
