import Foundation

/// The cards in a CSV file from ManaBox that belong in one library. The file can have a whole collection, or a single
/// binder or list, which doesn't say what it's called.
nonisolated struct ManaBoxExport: Sendable {
    /// Why some of the cards in the file aren't in `archive`.
    enum Exclusion: CaseIterable, Sendable {
        /// Lists and decks can have cards that aren't owned, or that are in a binder too. The lists leave out the ones in
        /// binders instead.
        case binder, list, deck
        /// Would count as much as the real card.
        case proxy
        case missingQuantity
    }

    enum ReadingError: Error {
        case wrongFormat
    }

    private enum Column: String {
        case name = "name"
        case setCode = "set code"
        case collectorNumber = "collector number"
        case finish = "foil"
        case quantity = "quantity"
        case scryfallID = "scryfall id"
        case language = "language"
        // Not in every file.
        case binderName = "binder name"
        case binderType = "binder type"
        case proxy = "proxy"

        static let required = [
            name, setCode, collectorNumber, finish, quantity, scryfallID, language,
        ]
    }

    /// Has a node for each binder or list, in the order that they first appear in the file. Cards that aren't in one are
    /// right in its root.
    let archive: CollectionArchive
    /// How many cards were left out for each reason.
    private(set) var excludedCounts: [Exclusion: Int] = [:]

    init(_ data: Data, for library: CardLibrary) throws {
        let rows = CSV.rows(in: data)
        // Goes by name, because the columns depend on ManaBox's version and on what was exported.
        let header = (rows.first ?? []).enumerated().map { index, name in
            (name.trimmingCharacters(in: .whitespaces).lowercased(), index)
        }
        let columns = Dictionary(header) { first, _ in first }
        guard Column.required.allSatisfy({ columns[$0.rawValue] != nil }) else {
            throw ReadingError.wrongFormat
        }

        var root = CollectionArchive.Node(
            name: "",
            kindName: library.importKind.rawValue,
            colorName: NodeColor.blue.rawValue
        )
        var nodeIndices: [String: Int] = [:]
        // Has to be the same for every card, so that they're sorted by name when they're sorted by date.
        let date = Date.now
        for row in rows.dropFirst() {
            func value(_ column: Column) -> String {
                guard let index = columns[column.rawValue], row.indices.contains(index) else { return "" }
                return row[index].trimmingCharacters(in: .whitespaces)
            }

            guard let quantity = Int(value(.quantity)), quantity > 0 else {
                excludedCounts[.missingQuantity, default: 0] += 1
                continue
            }
            let exclusion: Exclusion? = switch value(.binderType).lowercased() {
            case "binder" where library == .lists: .binder
            case "list" where library == .collection: .list
            case "deck": .deck
            default: value(.proxy).lowercased() == "true" ? .proxy : nil
            }
            if let exclusion {
                excludedCounts[exclusion, default: 0] += quantity
                continue
            }

            let card = CollectionArchive.Card(
                // The ID of the English printing, if there is one, no matter what language the card is in.
                printingID: UUID(uuidString: value(.scryfallID)),
                name: value(.name),
                setCode: value(.setCode).lowercased(),
                collectorNumber: value(.collectorNumber),
                // Can also be "normal", which counts as regular.
                finishName: value(.finish).lowercased(),
                languageCode: Self.languageCode(for: value(.language)),
                quantity: quantity,
                dateAdded: date,
                isFavorite: false
            )
            let binderName = value(.binderName)
            if binderName.isEmpty {
                root.cards.append(card)
            } else if let index = nodeIndices[binderName] {
                root.children[index].cards.append(card)
            } else {
                nodeIndices[binderName] = root.children.count
                root.children.append(
                    CollectionArchive.Node(
                        name: binderName,
                        kindName: library.importedKind.rawValue,
                        colorName: NodeColor.blue.rawValue,
                        cards: [card]
                    )
                )
            }
        }
        archive = CollectionArchive(root: root, from: library)
    }

    /// ManaBox uses the same codes as Scryfall, except for Chinese. `nil` if the file doesn't say.
    private static func languageCode(for code: String) -> String? {
        switch code.lowercased() {
        case "": nil
        case "zh_cn": "zhs"
        case "zh_tw": "zht"
        case let code: code
        }
    }
}
