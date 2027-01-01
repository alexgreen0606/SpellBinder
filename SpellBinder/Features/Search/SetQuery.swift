import Foundation

/// What the user typed to find a set, by its name or its code, like “LTR”. Every search for sets uses this, so they all find the
/// same ones.
struct SetQuery {
    /// How well a set matches, best first.
    enum Rank: Int, Comparable {
        /// It's the whole name or code. Everything matches like this if there's no text.
        case exact
        /// The name or code starts with it.
        case start
        case other

        static func < (first: Rank, second: Rank) -> Bool { first.rawValue < second.rawValue }
    }

    private let isEmpty: Bool
    private let words: [String]
    private let text: String

    init(_ text: String) {
        isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        words = Self.words(in: text)
        self.text = words.joined(separator: " ")
    }

    /// `nil` if the set doesn't match. For that, every word has to be in its name, or be the start of its code.
    ///
    /// `searchableName` is what `searchableName(of:)` returns.
    func rank(searchableName: String, code: String) -> Rank? {
        guard !isEmpty else { return .exact }
        let code = code.lowercased()
        // Nothing matches text that's just punctuation.
        guard !words.isEmpty, words.allSatisfy({ searchableName.contains($0) || code.hasPrefix($0) }) else { return nil }
        if searchableName == text || code == text { return .exact }
        return searchableName.hasPrefix(text) || code.hasPrefix(text) ? .start : .other
    }

    func rank(name: String, code: String) -> Rank? {
        rank(searchableName: Self.searchableName(of: name), code: code)
    }

    /// The words of a set's name, with a space between them. Keep it when searching many sets often.
    static func searchableName(of name: String) -> String {
        words(in: name).joined(separator: " ")
    }

    /// Without accents and punctuation.
    private static func words(in text: String) -> [String] {
        ScryfallClient.searchWords(in: text.folding(options: .diacriticInsensitive, locale: nil))
    }
}
