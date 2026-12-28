import Foundation
import Observation

/// Reads a ManaBox export and looks up its cards.
@Observable
final class ManaBoxImporter {
    enum Phase {
        case choosingFile
        /// Reading the file, or looking up its cards.
        case loading
        /// The connection failed. Loading again continues from there.
        case failed
        case ready(ManaBoxImport)
    }

    enum FileProblem {
        case unreadable
        case wrongFormat
    }

    private(set) var phase = Phase.choosingFile
    /// What's wrong with the latest file, if there's anything.
    private(set) var fileProblem: FileProblem?
    private(set) var export: ManaBoxExport?
    /// How much of the lookup is done, from 0 to 1.
    private(set) var progress = 0.0

    @ObservationIgnored
    private var printings: [ScryfallClient.CardIdentifier: ScryfallClient.CardResult] = [:]

    var loadedPrintings: [ScryfallClient.CardResult] { Array(printings.values) }

    /// Reads a file that the user chose, then looks up its cards.
    func load(_ url: URL) async {
        phase = .loading
        fileProblem = nil
        progress = 0
        do {
            export = try await Self.read(url)
        } catch {
            fileProblem = error is ManaBoxExport.ReadingError ? .wrongFormat : .unreadable
            phase = .choosingFile
            return
        }
        await loadPrintings()
    }

    /// Looks up the cards that haven't been found yet.
    func loadPrintings() async {
        guard let export else { return }
        phase = .loading
        do {
            // Only tries an entry's next identifier if there's nothing for the one before it.
            let maxIdentifierCount = export.entries.map(\.identifiers.count).max() ?? 0
            for index in 0..<maxIdentifierCount {
                let identifiers = export.entries.compactMap { entry -> ScryfallClient.CardIdentifier? in
                    let identifiers = entry.identifiers
                    let isFound = identifiers.contains { printings[$0] != nil }
                    return isFound || !identifiers.indices.contains(index) ? nil : identifiers[index]
                }
                try await loadPrintings(for: Array(Set(identifiers)), of: export)
            }
        } catch {
            // Closing the sheet cancels this, and then there's nothing left to show.
            if !Task.isCancelled {
                phase = .failed
            }
            return
        }
        phase = .ready(ManaBoxImport(export, printings: printings))
    }

    private func loadPrintings(
        for identifiers: [ScryfallClient.CardIdentifier],
        of export: ManaBoxExport
    ) async throws {
        var remaining = identifiers[...]
        while !remaining.isEmpty {
            let batch = Array(remaining.prefix(ScryfallClient.maxIDCount))
            remaining = remaining.dropFirst(batch.count)
            for card in try await ScryfallClient.cards(matching: batch) {
                printings[.id(card.id)] = card
                printings[.number(card.collectorNumber, setCode: card.setCode)] = card
            }
            let foundCount = export.entries.count { entry in
                entry.identifiers.contains { printings[$0] != nil }
            }
            progress = Double(foundCount) / Double(export.entries.count)
            // Scryfall limits how often it can be asked. Also waits after the last batch, because another
            // lookup can follow.
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    @concurrent
    private static func read(_ url: URL) async throws -> ManaBoxExport {
        // Files outside of the app need permission.
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try ManaBoxExport(Data(contentsOf: url))
    }
}
