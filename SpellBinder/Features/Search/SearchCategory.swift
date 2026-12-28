import SwiftUI

/// What the search page looks for.
enum SearchCategory: CaseIterable {
    case cards
    case sets
    case decks

    var title: LocalizedStringKey {
        switch self {
        case .cards: "Cards"
        case .sets: "Sets"
        case .decks: "Decks"
        }
    }

    var searchPrompt: LocalizedStringKey {
        switch self {
        case .cards: "Search card names..."
        case .sets: "Search set names..."
        case .decks: "Search deck names..."
        }
    }
}
