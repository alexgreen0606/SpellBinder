import Foundation
import Observation

/// Finds sets by name. Loads all of them once, so searching them doesn't have to wait for anything.
@Observable
final class SetSearch {
    enum Phase {
        case loading
        case loaded
        case failed
    }

    private struct Entry {
        let set: ScryfallClient.CardSet
        /// The words of its name, with a space between them.
        let searchableName: String
    }

    private(set) var phase = Phase.loading
    private var entries: [Entry] = []

    /// Does nothing if they've already loaded.
    func load() async {
        if case .loaded = phase { return }
        phase = .loading
        do {
            let sets = try await ScryfallClient.allSets()
            entries = sets.map { Entry(set: $0, searchableName: Self.words(in: $0.name).joined(separator: " ")) }
            phase = .loaded
        } catch {
            // It only gets canceled when the results go away. They load again once they're back.
            if !Task.isCancelled {
                phase = .failed
            }
        }
    }

    /// The sets whose name contains every word in `text`: exact matches first, then names that start with it, then the
    /// others. Newest first within each, with main sets before the ones that go with them.
    func sets(named text: String) -> [ScryfallClient.CardSet] {
        let words = Self.words(in: text)
        guard !words.isEmpty else { return [] }
        let searchedName = words.joined(separator: " ")
        let matches = entries
            .filter { entry in words.allSatisfy(entry.searchableName.contains) }
            .map { entry in
                let rank = if entry.searchableName == searchedName {
                    0
                } else {
                    entry.searchableName.hasPrefix(searchedName) ? 1 : 2
                }
                return (set: entry.set, rank: rank)
            }
        return matches.sorted { first, second in
            if first.rank != second.rank {
                return first.rank < second.rank
            }
            let dates = (first.set.releasedAt ?? "", second.set.releasedAt ?? "")
            if dates.0 != dates.1 {
                return dates.0 > dates.1
            }
            let areMain = (first.set.parentSetCode == nil, second.set.parentSetCode == nil)
            if areMain.0 != areMain.1 {
                return areMain.0
            }
            return first.set.name.localizedStandardCompare(second.set.name) == .orderedAscending
        }
        .map(\.set)
    }

    private static func words(in text: String) -> [String] {
        ScryfallClient.searchWords(in: text.folding(options: .diacriticInsensitive, locale: nil))
    }
}
