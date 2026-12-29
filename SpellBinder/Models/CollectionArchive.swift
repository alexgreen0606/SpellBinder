import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Everything inside a node or at the top level of a library, in a form that can be saved as a file and imported again.
///
/// Files from older versions of the app have to stay readable, so only add properties that are optional. Increase
/// `currentVersion` for any other change.
nonisolated struct CollectionArchive: Codable, Sendable {
    /// Copies of one printing that were added at the same time.
    ///
    /// Only has enough to find the card on Scryfall again, which keeps the file small.
    struct Card: Codable, Sendable {
        /// Scryfall's ID for the printing.
        let printingID: UUID?
        let name: String
        let setCode: String
        let collectorNumber: String
        let finishName: String
        /// `nil` if it's unknown.
        let languageCode: String?
        let quantity: Int
        let dateAdded: Date?
        let isFavorite: Bool
    }

    struct Node: Codable, Sendable {
        let name: String
        let kindName: String
        let colorName: String
        var cardSortingName: String?
        var cardGroupingName: String?
        /// In the user's own order.
        var children: [Node] = []
        var cards: [Card] = []

        /// Includes the ones in nodes inside this one.
        var allCards: [Card] { cards + children.flatMap(\.allCards) }
    }

    enum ReadingError: Error {
        case wrongFormat
        /// A newer version of the app made the file.
        case newerVersion
    }

    /// The part that every version of the app can read.
    private struct Header: Decodable {
        let format: String
        let version: Int
    }

    private static let formatName = "SpellBinder"
    private static let currentVersion = 1

    private let format: String
    private let version: Int
    /// The raw value of the library that everything is from.
    let libraryName: String
    /// What was exported. Its name and kind don't matter when it's imported.
    let root: Node

    init(root: Node, from library: CardLibrary) {
        format = Self.formatName
        version = Self.currentVersion
        libraryName = library.rawValue
        self.root = root
    }

    init(_ data: Data) throws {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == Self.formatName else {
            throw ReadingError.wrongFormat
        }
        guard header.version <= Self.currentVersion else {
            throw ReadingError.newerVersion
        }
        do {
            self = try decoder.decode(Self.self, from: data)
        } catch {
            throw ReadingError.wrongFormat
        }
    }
}

nonisolated extension CollectionArchive: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

@MainActor
extension CollectionArchive.Node {
    /// Copies a node and everything inside it.
    init(_ node: CollectionNode) {
        self.init(
            name: node.name,
            kindName: node.kindName,
            colorName: node.colorName,
            cardSortingName: node.cardSortingName,
            cardGroupingName: node.cardGroupingName,
            children: (node.children ?? []).inManualOrder().map { Self($0) },
            cards: (node.cards ?? []).map { CollectionArchive.Card($0) }
        )
    }
}

@MainActor
extension CollectionArchive.Card {
    init(_ card: CollectionCard) {
        self.init(
            printingID: card.printingID,
            name: card.name,
            setCode: card.setCode,
            collectorNumber: card.collectorNumber,
            finishName: card.finishName,
            languageCode: card.languageCode,
            quantity: card.quantity,
            dateAdded: card.dateAdded,
            isFavorite: card.isFavorite
        )
    }
}

nonisolated extension CollectionArchive.Card {
    /// What to look up the printing by, best first. Scryfall sometimes replaces an ID.
    var identifiers: [ScryfallClient.CardIdentifier] {
        var identifiers: [ScryfallClient.CardIdentifier] = []
        if let printingID {
            identifiers.append(.id(printingID))
        }
        if !setCode.isEmpty, !collectorNumber.isEmpty {
            identifiers.append(.number(collectorNumber, setCode: setCode))
        }
        return identifiers
    }
}
