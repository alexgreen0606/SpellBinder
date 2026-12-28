import Foundation

/// The cards in a CSV file from ManaBox, which can have a whole collection or a single binder.
nonisolated struct ManaBoxExport: Sendable {
    /// Copies of one printing that are all kept in the same place.
    struct Entry: Sendable {
        let name: String
        let setCode: String
        let collectorNumber: String
        /// The ID of the English printing, if there is one, no matter what language the card is in.
        let scryfallID: UUID?
        let finish: CardFinish
        /// `nil` if the file doesn't say.
        let language: CardLanguage?
        let quantity: Int
        /// `nil` in the export of a single binder, which doesn't say what it's called.
        let binderName: String?
    }

    /// Why some of the cards in the file aren't in `entries`.
    enum Exclusion: CaseIterable, Sendable {
        /// Lists and decks can have cards that aren't owned, or that are in a binder too.
        case list, deck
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

    private(set) var entries: [Entry] = []
    /// How many cards were left out for each reason.
    private(set) var excludedCounts: [Exclusion: Int] = [:]

    init(_ data: Data) throws {
        let rows = CSV.rows(in: data)
        // Goes by name, because the columns depend on ManaBox's version and on what was exported.
        let header = (rows.first ?? []).enumerated().map { index, name in
            (name.trimmingCharacters(in: .whitespaces).lowercased(), index)
        }
        let columns = Dictionary(header) { first, _ in first }
        guard Column.required.allSatisfy({ columns[$0.rawValue] != nil }) else {
            throw ReadingError.wrongFormat
        }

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
            case "list": .list
            case "deck": .deck
            default: value(.proxy).lowercased() == "true" ? .proxy : nil
            }
            if let exclusion {
                excludedCounts[exclusion, default: 0] += quantity
                continue
            }

            let binderName = value(.binderName)
            entries.append(
                Entry(
                    name: value(.name),
                    setCode: value(.setCode).lowercased(),
                    collectorNumber: value(.collectorNumber),
                    scryfallID: UUID(uuidString: value(.scryfallID)),
                    // Anything else is "normal".
                    finish: CardFinish(rawValue: value(.finish).lowercased()) ?? .regular,
                    language: Self.language(for: value(.language)),
                    quantity: quantity,
                    binderName: binderName.isEmpty ? nil : binderName
                )
            )
        }
    }

    /// ManaBox uses the same codes as Scryfall, except for Chinese.
    private static func language(for code: String) -> CardLanguage? {
        switch code.lowercased() {
        case "": nil
        case "zh_cn": CardLanguage(code: "zhs")
        case "zh_tw": CardLanguage(code: "zht")
        case let code: CardLanguage(code: code)
        }
    }
}
