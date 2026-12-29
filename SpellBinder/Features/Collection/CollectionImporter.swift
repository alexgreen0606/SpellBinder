import Foundation
import Observation
import UniformTypeIdentifiers

/// Reads an exported file and looks up its cards.
@Observable
final class CollectionImporter {
    /// An app that the file can be from.
    nonisolated enum Source: CaseIterable, Sendable {
        case spellBinder, manaBox

        var fileType: UTType {
            switch self {
            case .spellBinder: .json
            case .manaBox: .commaSeparatedText
            }
        }
    }

    enum Phase {
        case choosingFile
        /// Reading the file, or looking up its cards.
        case loading
        /// The connection failed. Loading again continues from there.
        case failed
        case ready(CollectionImport)
    }

    enum FileProblem {
        case unreadable
        case wrongFormat
        case newerVersion
    }

    nonisolated private struct File: Sendable {
        /// Doesn't include the extension.
        let name: String
        let archive: CollectionArchive
        let excludedCounts: [ManaBoxExport.Exclusion: Int]
    }

    let source: Source
    /// The library to import into.
    let library: CardLibrary
    private(set) var phase = Phase.choosingFile
    /// What's wrong with the latest file, if there's anything.
    private(set) var fileProblem: FileProblem?
    /// How much of the lookup is done, from 0 to 1.
    private(set) var progress = 0.0
    private var file: File?

    @ObservationIgnored
    private var printings: [ScryfallClient.CardIdentifier: ScryfallClient.CardResult] = [:]

    init(source: Source, library: CardLibrary) {
        self.source = source
        self.library = library
    }

    var loadedPrintings: [ScryfallClient.CardResult] { Array(printings.values) }

    /// How many cards in the file aren't imported, for each reason. Only for files from ManaBox.
    var excludedCounts: [ManaBoxExport.Exclusion: Int] { file?.excludedCounts ?? [:] }

    /// Reads a file that the user chose, then looks up its cards.
    func load(_ url: URL) async {
        phase = .loading
        fileProblem = nil
        progress = 0
        do {
            file = try await Self.read(url, from: source, for: library)
        } catch {
            fileProblem = switch error {
            case CollectionArchive.ReadingError.newerVersion: .newerVersion
            case is CollectionArchive.ReadingError, is ManaBoxExport.ReadingError: .wrongFormat
            default: .unreadable
            }
            phase = .choosingFile
            return
        }
        await loadPrintings()
    }

    /// Looks up the cards that haven't been found yet.
    func loadPrintings() async {
        guard let file else { return }
        phase = .loading
        let cardIdentifiers = file.archive.root.allCards.map(\.identifiers)
        do {
            // Only tries a card's next identifier if there's nothing for the one before it.
            let maxIdentifierCount = cardIdentifiers.map(\.count).max() ?? 0
            for index in 0..<maxIdentifierCount {
                let identifiers = cardIdentifiers.compactMap { identifiers -> ScryfallClient.CardIdentifier? in
                    let isFound = identifiers.contains { printings[$0] != nil }
                    return isFound || !identifiers.indices.contains(index) ? nil : identifiers[index]
                }
                try await loadPrintings(for: Array(Set(identifiers)), of: cardIdentifiers)
            }
        } catch {
            // Closing the sheet cancels this, and then there's nothing left to show.
            if !Task.isCancelled {
                phase = .failed
            }
            return
        }
        phase = .ready(
            CollectionImport(
                file.archive,
                named: file.name,
                for: library,
                // Another app's binder is only there for the cards in it.
                keepsEmptyNodes: source == .spellBinder,
                printings: printings
            )
        )
    }

    /// `cardIdentifiers` has the ones of every card in the file.
    private func loadPrintings(
        for identifiers: [ScryfallClient.CardIdentifier],
        of cardIdentifiers: [[ScryfallClient.CardIdentifier]]
    ) async throws {
        var remaining = identifiers[...]
        while !remaining.isEmpty {
            let batch = Array(remaining.prefix(ScryfallClient.maxIDCount))
            remaining = remaining.dropFirst(batch.count)
            for card in try await ScryfallClient.cards(matching: batch) {
                printings[.id(card.id)] = card
                printings[.number(card.collectorNumber, setCode: card.setCode)] = card
            }
            let foundCount = cardIdentifiers.count { identifiers in
                identifiers.contains { printings[$0] != nil }
            }
            progress = Double(foundCount) / Double(cardIdentifiers.count)
            // Scryfall limits how often it can be asked. Also waits after the last batch, because another
            // lookup can follow.
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    @concurrent
    private static func read(_ url: URL, from source: Source, for library: CardLibrary) async throws -> File {
        // Files outside of the app need permission.
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let data = try Data(contentsOf: url)
        let name = url.deletingPathExtension().lastPathComponent
        switch source {
        case .spellBinder:
            return File(name: name, archive: try CollectionArchive(data), excludedCounts: [:])
        case .manaBox:
            let export = try ManaBoxExport(data, for: library)
            return File(name: name, archive: export.archive, excludedCounts: export.excludedCounts)
        }
    }
}
