import Foundation
import Observation

/// Finds sets by name or code, or all of them without one. Loads all of them once, so searching them doesn't have to wait for anything.
@Observable
final class SetSearch {
    enum Phase {
        case loading
        case loaded
        case failed
    }

    private struct Entry {
        let set: ScryfallClient.CardSet
        /// What a `SetQuery` looks at.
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
            entries = sets.map { Entry(set: $0, searchableName: SetQuery.searchableName(of: $0.name)) }
            phase = .loaded
        } catch {
            // It only gets canceled when the results go away. They load again once they're back.
            if !Task.isCancelled {
                phase = .failed
            }
        }
    }

    /// The sets whose name or code matches `text`: exact matches first, then ones that start with it, then the others. Newest
    /// first within each, with main sets before the ones that go with them. Every set if there's no text.
    func sets(matching text: String) -> [ScryfallClient.CardSet] {
        let query = SetQuery(text)
        let matches = entries.compactMap { entry in
            query.rank(searchableName: entry.searchableName, code: entry.set.code).map { (set: entry.set, rank: $0) }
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
}
