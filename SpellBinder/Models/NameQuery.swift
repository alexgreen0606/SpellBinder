import Foundation

/// What the user typed to find cards or nodes by their names. Ignores accents, punctuation, and the order of the words.
struct NameQuery {
    private let words: [String]

    /// `nil` if there's no text.
    init?(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        words = SetQuery.searchableName(of: text).split(separator: " ").map(String.init)
    }

    /// Whether every word is in the name.
    func matches(_ name: String) -> Bool {
        // Nothing matches text that's just punctuation.
        guard !words.isEmpty else { return false }
        let name = SetQuery.searchableName(of: name)
        return words.allSatisfy(name.contains)
    }

    /// A card can have another name printed on it than its official one.
    func matches(_ card: CollectionCard) -> Bool {
        let printedName = card.printedName
        let name = card.name
        return matches(printedName) || name != printedName && matches(name)
    }
}
